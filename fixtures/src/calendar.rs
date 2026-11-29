//! Calendar v3: freeBusy and events (fixtures §I, C2, C3).

use std::collections::HashMap;
use std::sync::OnceLock;

use axum::body::{Body, Bytes};
use axum::extract::{Path, Query};
use axum::http::{HeaderMap, StatusCode};
use axum::response::Response;
use serde_json::{Map, Value, json};

use crate::{bytes_response, fixture, google_error, json_response, time, unauthorized};

/// POST `/calendar/v3/freeBusy`: `freebusy.json`'s busy intervals as a
/// weekly pattern from its `timeMin`, a UTC Monday 00:00, repeated on every
/// UTC week that meets [`timeMin`, `timeMax`) and clipped to it, so the busy
/// times never depend on the window (fixtures C2, V4).
pub async fn free_busy(headers: HeaderMap, body: Bytes) -> Response {
    if let Some(res) = unauthorized(&headers) {
        return res;
    }
    let req: Value = match serde_json::from_slice(&body) {
        Ok(v) => v,
        Err(_) => return google_error(StatusCode::BAD_REQUEST, "Parse Error", "parseError"),
    };
    let Some(min) = req["timeMin"].as_str().and_then(time::parse) else {
        return bad_request("timeMin");
    };
    let Some(max) = req["timeMax"].as_str().and_then(time::parse) else {
        return bad_request("timeMax");
    };
    if max <= min {
        return google_error(
            StatusCode::BAD_REQUEST,
            "The specified time range is empty.",
            "timeRangeEmpty",
        );
    }

    let busy: Vec<Value> = weekly_busy(min, max)
        .into_iter()
        .map(|(s, e)| json!({ "start": time::format(s), "end": time::format(e) }))
        .collect();

    let ids: Vec<String> = match req["items"].as_array() {
        Some(items) if !items.is_empty() => items
            .iter()
            .filter_map(|i| i["id"].as_str().map(str::to_string))
            .collect(),
        _ => vec!["primary".to_string()],
    };
    let mut calendars = Map::new();
    for id in ids {
        calendars.insert(id, json!({ "busy": busy }));
    }
    let out = json!({
        "kind": "calendar#freeBusy",
        "timeMin": time::format_millis(min),
        "timeMax": time::format_millis(max),
        "calendars": calendars,
    });
    json_response(StatusCode::OK, &out)
}

const WEEK: i64 = 7 * 86_400;

/// The fixture's Monday and its busy intervals as offsets from it,
/// parsed once per process: every freeBusy call read and parsed the
/// embedded JSON again (fixtures B3).
fn pattern() -> &'static (i64, Vec<(i64, i64)>) {
    static PATTERN: OnceLock<(i64, Vec<(i64, i64)>)> = OnceLock::new();
    PATTERN.get_or_init(parse_pattern)
}

fn parse_pattern() -> (i64, Vec<(i64, i64)>) {
    let fx = fixture::freebusy();
    let monday = fx["timeMin"]
        .as_str()
        .and_then(time::parse)
        .expect("freebusy.json timeMin");
    let offsets = fx["calendars"]["primary"]["busy"]
        .as_array()
        .expect("freebusy.json busy list")
        .iter()
        .map(|b| {
            let at = |k: &str| time::parse(b[k].as_str().expect("busy time")).expect("RFC 3339");
            (at("start") - monday, at("end") - monday)
        })
        .collect();
    (monday, offsets)
}

/// The pattern on every week meeting [min, max), clipped to it, in order.
fn weekly_busy(min: i64, max: i64) -> Vec<(i64, i64)> {
    let (monday, offsets) = pattern();
    let monday = *monday;
    let mut week = monday + (min - monday).div_euclid(WEEK) * WEEK;
    let mut out = Vec::new();
    while week < max {
        for (s, e) in offsets {
            let (s, e) = ((week + s).max(min), (week + e).min(max));
            if s < e {
                out.push((s, e));
            }
        }
        week += WEEK;
    }
    out
}

fn bad_request(field: &str) -> Response {
    google_error(
        StatusCode::BAD_REQUEST,
        &format!("Missing {field} parameter."),
        "required",
    )
}

/// Fields the server owns; a request body never overwrites them.
const OWNED: [&str; 12] = [
    "kind",
    "etag",
    "id",
    "htmlLink",
    "created",
    "updated",
    "creator",
    "organizer",
    "iCalUID",
    "sequence",
    "hangoutLink",
    "conferenceData",
];

/// POST `/calendar/v3/calendars/primary/events`: `event.json` with the
/// request's fields; id from a hash of the body (V1); a Meet link only when
/// `conferenceDataVersion=1`, as Google does.
pub async fn insert(
    Query(query): Query<HashMap<String, String>>,
    headers: HeaderMap,
    body: Bytes,
) -> Response {
    let req = match event_request(&headers, &body) {
        Ok(req) => req,
        Err(res) => return *res,
    };
    let mut event = build_event(&event_id(&body), &req, 0);
    if query.get("conferenceDataVersion").map(String::as_str) != Some("1")
        && let Some(obj) = event.as_object_mut()
    {
        obj.remove("hangoutLink");
        obj.remove("conferenceData");
    }
    json_response(StatusCode::OK, &event)
}

/// PATCH `/calendar/v3/calendars/primary/events/:id`: `event.json` with
/// that id and the patch's fields; a moved start or end bumps `sequence`.
pub async fn patch(Path(id): Path<String>, headers: HeaderMap, body: Bytes) -> Response {
    let req = match event_request(&headers, &body) {
        Ok(req) => req,
        Err(res) => return *res,
    };
    let moved = req.contains_key("start") || req.contains_key("end");
    json_response(StatusCode::OK, &build_event(&id, &req, i64::from(moved)))
}

/// DELETE `/calendar/v3/calendars/primary/events/:id` → 204.
pub async fn delete(headers: HeaderMap) -> Response {
    if let Some(res) = unauthorized(&headers) {
        return res;
    }
    Response::builder()
        .status(StatusCode::NO_CONTENT)
        .body(Body::empty())
        .expect("204")
}

/// The request's JSON object, or the response that refuses it: 401 for an
/// `expired` token, 400 for a body that is not an object, 500 with
/// `error-500.json` for a summary holding `[fail]` (fixtures C3).
fn event_request(headers: &HeaderMap, body: &[u8]) -> Result<Map<String, Value>, Box<Response>> {
    if let Some(res) = unauthorized(headers) {
        return Err(Box::new(res));
    }
    let Ok(Value::Object(req)) = serde_json::from_slice::<Value>(body) else {
        return Err(Box::new(google_error(
            StatusCode::BAD_REQUEST,
            "Parse Error",
            "parseError",
        )));
    };
    if req
        .get("summary")
        .and_then(Value::as_str)
        .is_some_and(|s| s.contains("[fail]"))
    {
        return Err(Box::new(bytes_response(
            StatusCode::INTERNAL_SERVER_ERROR,
            fixture::ERROR_500,
        )));
    }
    Ok(req)
}

/// A Google-shaped event id: 20 base32hex characters from FNV-1a of `body`.
fn event_id(body: &[u8]) -> String {
    const DIGITS: &[u8; 32] = b"0123456789abcdefghijklmnopqrstuv";
    let halves = [fnv1a(body, 0), fnv1a(body, 1)];
    (0..20)
        .map(|i| {
            let h = halves[i / 10] >> (5 * (i % 10));
            DIGITS[(h & 31) as usize] as char
        })
        .collect()
}

/// `event.json` for `id`, overlaid with the request's non-owned fields.
fn build_event(id: &str, req: &Map<String, Value>, sequence: i64) -> Value {
    let mut event = fixture::event();
    let obj = event.as_object_mut().expect("event.json is an object");
    for (k, v) in req {
        if !OWNED.contains(&k.as_str()) {
            obj.insert(k.clone(), v.clone());
        }
    }
    let code = meet_code(id);
    let link = format!("https://meet.google.com/{code}");
    obj.insert("id".into(), json!(id));
    let etag = fnv1a(id.as_bytes(), 2) % 10_000_000_000_000_000;
    obj.insert("etag".into(), json!(format!("\"{etag:016}\"")));
    obj.insert(
        "htmlLink".into(),
        json!(format!(
            "https://www.google.com/calendar/event?eid={}",
            base64url(id.as_bytes())
        )),
    );
    obj.insert("iCalUID".into(), json!(format!("{id}@google.com")));
    obj.insert("sequence".into(), json!(sequence));
    obj.insert("hangoutLink".into(), json!(link));
    let conf = &mut obj["conferenceData"];
    conf["conferenceId"] = json!(code);
    conf["entryPoints"][0]["uri"] = json!(link);
    conf["entryPoints"][0]["label"] = json!(format!("meet.google.com/{code}"));
    if let Some(rid) = req
        .get("conferenceData")
        .and_then(|c| c["createRequest"]["requestId"].as_str())
    {
        conf["createRequest"]["requestId"] = json!(rid);
    }
    event
}

/// A Meet code `xxx-xxxx-xxx` from FNV-1a of the event id, so an event keeps
/// its link across insert and patch.
fn meet_code(id: &str) -> String {
    let mut h = fnv1a(id.as_bytes(), 3);
    let mut code = String::with_capacity(12);
    for i in 0..10 {
        if i == 3 || i == 7 {
            code.push('-');
        }
        code.push((b'a' + (h % 26) as u8) as char);
        h /= 26;
    }
    code
}

/// FNV-1a 64 over `seed` then `bytes`: stable across Rust releases, unlike
/// `DefaultHasher`, so ids never change under a toolchain bump (V1).
fn fnv1a(bytes: &[u8], seed: u8) -> u64 {
    let mut h: u64 = 0xcbf2_9ce4_8422_2325;
    for &b in std::iter::once(&seed).chain(bytes) {
        h ^= u64::from(b);
        h = h.wrapping_mul(0x0100_0000_01b3);
    }
    h
}

/// URL-safe base64 without padding, as Google writes `eid`.
fn base64url(bytes: &[u8]) -> String {
    const T: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
    let mut out = String::new();
    for chunk in bytes.chunks(3) {
        let n = chunk
            .iter()
            .enumerate()
            .fold(0u32, |n, (i, &b)| n | u32::from(b) << (16 - 8 * i));
        for i in 0..=chunk.len() {
            out.push(T[(n >> (18 - 6 * i) & 63) as usize] as char);
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_pattern_is_parsed_once() {
        assert!(std::ptr::eq(pattern(), pattern()));
        assert_eq!(*pattern(), parse_pattern());
    }

    #[test]
    fn the_pattern_is_one_week_from_a_utc_monday() {
        let (monday, offsets) = pattern();
        // 1970-01-01 was a Thursday, so Mondays sit 4 days past a multiple of 7.
        assert_eq!(monday.rem_euclid(WEEK), 4 * 86_400);
        let mut last = 0;
        for &(s, e) in offsets {
            assert!(
                last <= s && s < e && e <= WEEK,
                "{s}..{e} out of order or week"
            );
            last = e;
        }
    }

    #[test]
    fn base64url_matches_the_fixture_link() {
        assert_eq!(
            base64url(b"fakeevent0000000000000000"),
            "ZmFrZWV2ZW50MDAwMDAwMDAwMDAwMDAwMA"
        );
        assert_eq!(base64url(b"a"), "YQ");
        assert_eq!(base64url(b"ab"), "YWI");
        assert_eq!(base64url(b"abc"), "YWJj");
    }

    #[test]
    fn fnv1a_is_the_published_function() {
        // FNV-1a 64 of "a" is 0xaf63dc4c8601ec8c: seed b'a' over no bytes.
        assert_eq!(fnv1a(b"", b'a'), 0xaf63_dc4c_8601_ec8c);
    }
}
