//! POST `/calendar/v3/freeBusy` → `freebusy.json` as a weekly pattern from
//! UTC Monday 00:00, repeated and clipped to the window (fixtures §I, C2,
//! C3, V1, V2, V4).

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
async fn the_weekly_pattern_repeats_on_any_utc_week() {
    let addr = common::start(0).await;
    // 2030-03-11 is a Monday; the window opens mid-morning, in +02:00.
    let body = query("2030-03-11T07:30:00+02:00", "2030-03-18T05:30:00Z");
    let res = common::post_json(addr, PATH, "t", &body).await;
    assert_eq!(res.status, 200);
    let v = res.json();
    assert_eq!(v["timeMin"], "2030-03-11T05:30:00.000Z");
    assert_eq!(v["timeMax"], "2030-03-18T05:30:00.000Z");
    assert_eq!(
        busy(&res),
        vec![
            ("2030-03-11T10:00:00Z".into(), "2030-03-11T11:00:00Z".into()),
            ("2030-03-12T13:00:00Z".into(), "2030-03-12T14:30:00Z".into()),
            ("2030-03-13T09:00:00Z".into(), "2030-03-13T09:30:00Z".into()),
            ("2030-03-14T15:00:00Z".into(), "2030-03-14T16:00:00Z".into()),
            ("2030-03-15T11:00:00Z".into(), "2030-03-15T12:00:00Z".into()),
        ]
    );
}

#[tokio::test]
async fn a_window_across_weeks_gets_both_weeks() {
    let addr = common::start(0).await;
    // Friday noon to Monday noon: Friday's tail and next Monday's interval.
    let body = query("2026-01-09T11:30:00Z", "2026-01-12T12:00:00Z");
    let res = common::post_json(addr, PATH, "t", &body).await;
    assert_eq!(
        busy(&res),
        vec![
            ("2026-01-09T11:30:00Z".into(), "2026-01-09T12:00:00Z".into()),
            ("2026-01-12T10:00:00Z".into(), "2026-01-12T11:00:00Z".into()),
        ]
    );
}

#[tokio::test]
async fn a_narrow_booking_query_sees_the_slot_page_busy() {
    let addr = common::start(0).await;
    let inside = query("2030-03-13T09:15:00Z", "2030-03-13T09:45:00Z");
    let res = common::post_json(addr, PATH, "t", &inside).await;
    assert_eq!(
        busy(&res),
        vec![("2030-03-13T09:15:00Z".into(), "2030-03-13T09:30:00Z".into())]
    );
    let outside = query("2030-03-13T09:30:00Z", "2030-03-13T10:00:00Z");
    assert!(busy(&common::post_json(addr, PATH, "t", &outside).await).is_empty());
}

/// `intervals` cut to [min, max), as RFC 3339 strings sort by time in UTC `Z` form.
fn clip(intervals: &[(String, String)], min: &str, max: &str) -> Vec<(String, String)> {
    intervals
        .iter()
        .filter_map(|(s, e)| {
            let s = if s.as_str() < min { min } else { s.as_str() };
            let e = if e.as_str() > max { max } else { e.as_str() };
            (s < e).then(|| (s.to_string(), e.to_string()))
        })
        .collect()
}

#[tokio::test]
async fn busy_never_depends_on_the_window() {
    let addr = common::start(0).await;
    let wide = busy(
        &common::post_json(
            addr,
            PATH,
            "t",
            &query("2026-03-02T00:00:00Z", "2026-03-30T00:00:00Z"),
        )
        .await,
    );
    assert_eq!(wide.len(), 20);
    // Windows of 7 h, every 5 h across the wide window; each sees the wide
    // window's busy clipped to it (V4). The Warsaw slot page's window,
    // Sunday 23:00 UTC, is among them.
    for step in 0..120 {
        let from = 1_772_409_600 + step * 5 * 3600; // 2026-03-02T00:00:00Z
        let (min, max) = (format_utc(from), format_utc(from + 7 * 3600));
        let narrow = busy(&common::post_json(addr, PATH, "t", &query(&min, &max)).await);
        assert_eq!(narrow, clip(&wide, &min, &max), "window {min} .. {max}");
    }
    let sunday = query("2026-03-08T23:00:00Z", "2026-03-15T23:00:00Z");
    let res = busy(&common::post_json(addr, PATH, "t", &sunday).await);
    assert_eq!(
        res,
        clip(&wide, "2026-03-08T23:00:00Z", "2026-03-15T23:00:00Z")
    );
    assert_eq!(res.len(), 5);
}

fn format_utc(secs: i64) -> String {
    fake_google::time::format(secs)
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
