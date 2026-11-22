//! Calendar v3: freeBusy (fixtures §I, C2).

use axum::body::Bytes;
use axum::http::{HeaderMap, StatusCode};
use axum::response::Response;
use serde_json::{Map, Value, json};

use crate::{fixture, google_error, json_response, time, unauthorized};

/// POST `/calendar/v3/freeBusy`: `freebusy.json`'s busy intervals, each
/// moved by (request `timeMin` − fixture `timeMin`) and cut to `timeMax`.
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

    let fx = fixture::freebusy();
    let anchor = fx["timeMin"]
        .as_str()
        .and_then(time::parse)
        .expect("freebusy.json timeMin");
    let shift = min - anchor;
    let busy: Vec<Value> = fx["calendars"]["primary"]["busy"]
        .as_array()
        .expect("freebusy.json busy list")
        .iter()
        .filter_map(|b| {
            let start = time::parse(b["start"].as_str()?)? + shift;
            let end = (time::parse(b["end"].as_str()?)? + shift).min(max);
            (start < end).then(|| json!({ "start": time::format(start), "end": time::format(end) }))
        })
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

fn bad_request(field: &str) -> Response {
    google_error(
        StatusCode::BAD_REQUEST,
        &format!("Missing {field} parameter."),
        "required",
    )
}
