//! POST `/calendar/v3/freeBusy` → `freebusy.json`, busy intervals rebased
//! onto the request's `timeMin` (fixtures §I, C2, C3, V1, V2).

mod common;

use serde_json::{Value, json};

const PATH: &str = "/calendar/v3/freeBusy";

fn query(time_min: &str, time_max: &str) -> String {
    json!({
        "timeMin": time_min,
        "timeMax": time_max,
        "timeZone": "UTC",
        "items": [{ "id": "primary" }]
    })
    .to_string()
}

fn busy(res: &common::Response) -> Vec<(String, String)> {
    res.json()["calendars"]["primary"]["busy"]
        .as_array()
        .expect("busy list")
        .iter()
        .map(|b| {
            (
                b["start"].as_str().unwrap().to_string(),
                b["end"].as_str().unwrap().to_string(),
            )
        })
        .collect()
}

#[tokio::test]
async fn the_fixture_window_returns_the_fixture() {
    let addr = common::start(0).await;
    let body = query("2026-01-05T00:00:00Z", "2026-01-12T00:00:00Z");
    let res = common::post_json(addr, PATH, "ya29.fake-access-token", &body).await;
    assert_eq!(res.status, 200);
    assert!(
        res.header("content-type")
            .unwrap()
            .starts_with("application/json")
    );
    assert_eq!(res.json(), common::fixture_json("freebusy.json"));
}

#[tokio::test]
async fn busy_intervals_are_offsets_from_time_min() {
    let addr = common::start(0).await;
    let body = query("2030-03-11T07:30:00+02:00", "2030-03-18T05:30:00Z");
    let res = common::post_json(addr, PATH, "t", &body).await;
    assert_eq!(res.status, 200);
    let v = res.json();
    assert_eq!(v["timeMin"], "2030-03-11T05:30:00.000Z");
    assert_eq!(v["timeMax"], "2030-03-18T05:30:00.000Z");
    assert_eq!(
        busy(&res),
        vec![
            ("2030-03-11T15:30:00Z".into(), "2030-03-11T16:30:00Z".into()),
            ("2030-03-12T18:30:00Z".into(), "2030-03-12T20:00:00Z".into()),
            ("2030-03-13T14:30:00Z".into(), "2030-03-13T15:00:00Z".into()),
            ("2030-03-14T20:30:00Z".into(), "2030-03-14T21:30:00Z".into()),
            ("2030-03-15T16:30:00Z".into(), "2030-03-15T17:30:00Z".into()),
        ]
    );
}

#[tokio::test]
async fn busy_is_cut_to_time_max() {
    let addr = common::start(0).await;
    let body = query("2026-01-05T00:00:00Z", "2026-01-06T13:30:00Z");
    let res = common::post_json(addr, PATH, "t", &body).await;
    assert_eq!(
        busy(&res),
        vec![
            ("2026-01-05T10:00:00Z".into(), "2026-01-05T11:00:00Z".into()),
            ("2026-01-06T13:00:00Z".into(), "2026-01-06T13:30:00Z".into()),
        ]
    );
}

#[tokio::test]
async fn every_requested_calendar_gets_the_busy_list() {
    let addr = common::start(0).await;
    let body = json!({
        "timeMin": "2026-01-05T00:00:00Z",
        "timeMax": "2026-01-12T00:00:00Z",
        "items": [{ "id": "primary" }, { "id": "owner@example.com" }]
    })
    .to_string();
    let v = common::post_json(addr, PATH, "t", &body).await.json();
    let fixture = common::fixture_json("freebusy.json");
    let want = &fixture["calendars"]["primary"];
    assert_eq!(&v["calendars"]["primary"], want);
    assert_eq!(&v["calendars"]["owner@example.com"], want);
}

#[tokio::test]
async fn same_request_same_bytes() {
    let addr = common::start(0).await;
    let body = query("2027-06-01T00:00:00Z", "2027-06-08T00:00:00Z");
    let a = common::post_json(addr, PATH, "t", &body).await;
    let b = common::post_json(addr, PATH, "t", &body).await;
    assert_eq!(a.body, b.body);
}

#[tokio::test]
async fn expired_access_token_is_401_with_the_fixture() {
    let addr = common::start(0).await;
    let body = query("2026-01-05T00:00:00Z", "2026-01-12T00:00:00Z");
    let res = common::post_json(addr, PATH, "expired", &body).await;
    assert_eq!(res.status, 401);
    assert_eq!(res.body, common::fixture("error-401.json"));
}

#[tokio::test]
async fn a_missing_time_min_is_400() {
    let addr = common::start(0).await;
    let body = json!({ "timeMax": "2026-01-12T00:00:00Z" }).to_string();
    let res = common::post_json(addr, PATH, "t", &body).await;
    assert_eq!(res.status, 400);
    let v: Value = res.json();
    assert_eq!(v["error"]["code"], 400);
}
