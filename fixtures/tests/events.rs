//! Calendar v3 events: insert w/ Meet link, patch, delete (fixtures §I,
//! C3, V1, V2).

mod common;

use serde_json::{Value, json};

const INSERT: &str = "/calendar/v3/calendars/primary/events?conferenceDataVersion=1";

fn event_path(id: &str) -> String {
    format!("/calendar/v3/calendars/primary/events/{id}")
}

/// The insert body a build sends for the booking in `event.json`.
fn insert_body(summary: &str) -> String {
    let fx = common::fixture_json("event.json");
    json!({
        "summary": summary,
        "description": fx["description"],
        "start": fx["start"],
        "end": fx["end"],
        "attendees": fx["attendees"],
        "conferenceData": {
            "createRequest": {
                "requestId": "fake-request",
                "conferenceSolutionKey": { "type": "hangoutsMeet" }
            }
        }
    })
    .to_string()
}

async fn send(
    addr: std::net::SocketAddr,
    method: &str,
    path: &str,
    token: &str,
    body: &str,
) -> common::Response {
    let auth = format!("Bearer {token}");
    common::send(
        addr,
        method,
        path,
        &[
            ("Content-Type", "application/json"),
            ("Authorization", &auth),
        ],
        body.as_bytes(),
    )
    .await
}

/// The parts of an event the server derives from its id.
fn meet_code(v: &Value) -> String {
    v["conferenceData"]["conferenceId"]
        .as_str()
        .unwrap()
        .to_string()
}

fn assert_consistent(v: &Value) {
    let id = v["id"].as_str().unwrap();
    assert!(
        id.len() >= 5 && id.bytes().all(|c| matches!(c, b'0'..=b'9' | b'a'..=b'v')),
        "{id}"
    );
    assert_eq!(v["iCalUID"], format!("{id}@google.com"));
    let code = meet_code(v);
    let parts: Vec<&str> = code.split('-').collect();
    assert_eq!(
        parts.iter().map(|p| p.len()).collect::<Vec<_>>(),
        vec![3, 4, 3],
        "{code}"
    );
    assert!(code.bytes().all(|c| c == b'-' || c.is_ascii_lowercase()));
    let link = format!("https://meet.google.com/{code}");
    assert_eq!(v["hangoutLink"], link);
    assert_eq!(v["conferenceData"]["entryPoints"][0]["uri"], link);
    assert_eq!(
        v["conferenceData"]["entryPoints"][0]["label"],
        format!("meet.google.com/{code}")
    );
    assert!(
        v["htmlLink"]
            .as_str()
            .unwrap()
            .starts_with("https://www.google.com/calendar/event?eid=")
    );
}

/// `event.json` with the id-derived fields taken from `v`.
fn fixture_with_ids_of(v: &Value) -> Value {
    let mut fx = common::fixture_json("event.json");
    for k in ["id", "etag", "htmlLink", "iCalUID", "hangoutLink"] {
        fx[k] = v[k].clone();
    }
    let code = meet_code(v);
    fx["conferenceData"]["conferenceId"] = json!(code);
    fx["conferenceData"]["entryPoints"][0]["uri"] =
        json!(format!("https://meet.google.com/{code}"));
    fx["conferenceData"]["entryPoints"][0]["label"] = json!(format!("meet.google.com/{code}"));
    fx
}

#[tokio::test]
async fn insert_returns_the_fixture_event_with_a_meet_link() {
    let addr = common::start(0).await;
    let res = send(addr, "POST", INSERT, "t", &insert_body("Intro call")).await;
    assert_eq!(res.status, 200);
    let v = res.json();
    assert_consistent(&v);
    assert_eq!(v, fixture_with_ids_of(&v));
}

#[tokio::test]
async fn insert_takes_the_request_fields() {
    let addr = common::start(0).await;
    let body = json!({
        "summary": "Call with Ann",
        "start": { "dateTime": "2031-07-01T09:00:00+02:00", "timeZone": "Europe/Warsaw" },
        "end": { "dateTime": "2031-07-01T09:45:00+02:00", "timeZone": "Europe/Warsaw" },
        "attendees": [{ "email": "ann@example.com" }]
    })
    .to_string();
    let v = send(addr, "POST", INSERT, "t", &body).await.json();
    assert_eq!(v["summary"], "Call with Ann");
    assert_eq!(v["start"]["dateTime"], "2031-07-01T09:00:00+02:00");
    assert_eq!(v["end"]["timeZone"], "Europe/Warsaw");
    assert_eq!(v["attendees"], json!([{ "email": "ann@example.com" }]));
    assert_consistent(&v);
}

#[tokio::test]
async fn same_insert_same_bytes_other_insert_other_id() {
    let addr = common::start(0).await;
    let a = send(addr, "POST", INSERT, "t", &insert_body("Intro call")).await;
    let b = send(addr, "POST", INSERT, "t", &insert_body("Intro call")).await;
    let c = send(addr, "POST", INSERT, "t", &insert_body("Other call")).await;
    assert_eq!(a.body, b.body);
    assert_ne!(a.json()["id"], c.json()["id"]);
    assert_ne!(meet_code(&a.json()), meet_code(&c.json()));
}

#[tokio::test]
async fn insert_without_conference_data_version_has_no_meet_link() {
    let addr = common::start(0).await;
    let path = "/calendar/v3/calendars/primary/events";
    let v = send(addr, "POST", path, "t", &insert_body("Intro call"))
        .await
        .json();
    assert!(v.get("hangoutLink").is_none());
    assert!(v.get("conferenceData").is_none());
}

#[tokio::test]
async fn insert_with_fail_in_summary_is_500_with_the_fixture() {
    let addr = common::start(0).await;
    let res = send(addr, "POST", INSERT, "t", &insert_body("Intro call [fail]")).await;
    assert_eq!(res.status, 500);
    assert_eq!(res.body, common::fixture("error-500.json"));
}

#[tokio::test]
async fn insert_with_expired_token_is_401_with_the_fixture() {
    let addr = common::start(0).await;
    let res = send(
        addr,
        "POST",
        INSERT,
        "expired",
        &insert_body("Intro call [fail]"),
    )
    .await;
    assert_eq!(res.status, 401);
    assert_eq!(res.body, common::fixture("error-401.json"));
}

#[tokio::test]
async fn insert_of_non_json_is_400() {
    let addr = common::start(0).await;
    let res = send(addr, "POST", INSERT, "t", "{").await;
    assert_eq!(res.status, 400);
}

#[tokio::test]
async fn patch_keeps_id_and_meet_link_and_takes_the_change() {
    let addr = common::start(0).await;
    let inserted = send(addr, "POST", INSERT, "t", &insert_body("Intro call"))
        .await
        .json();
    let id = inserted["id"].as_str().unwrap();
    let body = json!({
        "start": { "dateTime": "2026-01-06T10:00:00Z", "timeZone": "UTC" },
        "end": { "dateTime": "2026-01-06T10:30:00Z", "timeZone": "UTC" }
    })
    .to_string();
    let res = send(addr, "PATCH", &event_path(id), "t", &body).await;
    assert_eq!(res.status, 200);
    let v = res.json();
    assert_eq!(v["id"], id);
    assert_eq!(v["hangoutLink"], inserted["hangoutLink"]);
    assert_eq!(v["start"]["dateTime"], "2026-01-06T10:00:00Z");
    assert_eq!(v["sequence"], 1);
    assert_consistent(&v);
    let again = send(addr, "PATCH", &event_path(id), "t", &body).await;
    assert_eq!(res.body, again.body);
}

#[tokio::test]
async fn patch_of_the_summary_only_keeps_the_sequence() {
    let addr = common::start(0).await;
    let body = json!({ "summary": "Renamed" }).to_string();
    let v = send(addr, "PATCH", &event_path("abc123def456"), "t", &body)
        .await
        .json();
    assert_eq!(v["summary"], "Renamed");
    assert_eq!(v["sequence"], 0);
    assert_eq!(v["start"], common::fixture_json("event.json")["start"]);
}

#[tokio::test]
async fn patch_with_fail_in_summary_is_500_and_expired_is_401() {
    let addr = common::start(0).await;
    let body = json!({ "summary": "x [fail] y" }).to_string();
    let res = send(addr, "PATCH", &event_path("abc123def456"), "t", &body).await;
    assert_eq!(res.status, 500);
    assert_eq!(res.body, common::fixture("error-500.json"));
    let res = send(addr, "PATCH", &event_path("abc123def456"), "expired", "{}").await;
    assert_eq!(res.status, 401);
    assert_eq!(res.body, common::fixture("error-401.json"));
}

#[tokio::test]
async fn delete_is_204_and_expired_is_401() {
    let addr = common::start(0).await;
    let res = send(addr, "DELETE", &event_path("abc123def456"), "t", "").await;
    assert_eq!(res.status, 204);
    assert!(res.body.is_empty());
    let res = send(addr, "DELETE", &event_path("abc123def456"), "expired", "").await;
    assert_eq!(res.status, 401);
    assert_eq!(res.body, common::fixture("error-401.json"));
}
