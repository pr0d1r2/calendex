//! Calendar endpoints need `Authorization: Bearer <token>`: a missing or
//! malformed header, or the token `expired`, gets 401 with
//! `error-401.json` (fixtures C3).

mod common;

use std::net::SocketAddr;

const FREEBUSY: &str = "/calendar/v3/freeBusy";
const INSERT: &str = "/calendar/v3/calendars/primary/events?conferenceDataVersion=1";
const EVENT: &str = "/calendar/v3/calendars/primary/events/abc123def456";
const WINDOW: &str = r#"{"timeMin":"2026-01-05T00:00:00Z","timeMax":"2026-01-12T00:00:00Z"}"#;
const SUMMARY: &str = r#"{"summary":"Intro call"}"#;

/// Every calendar request, sent with `auth` as its whole `Authorization`
/// header (none when `None`).
async fn every_calendar_call(addr: SocketAddr, auth: Option<&str>) -> Vec<common::Response> {
    let mut out = Vec::new();
    for (method, path, body) in [
        ("POST", FREEBUSY, WINDOW),
        ("POST", INSERT, SUMMARY),
        ("PATCH", EVENT, SUMMARY),
        ("DELETE", EVENT, ""),
    ] {
        let mut headers = vec![("Content-Type", "application/json")];
        if let Some(a) = auth {
            headers.push(("Authorization", a));
        }
        out.push(common::send(addr, method, path, &headers, body.as_bytes()).await);
    }
    out
}

async fn assert_all_401(auth: Option<&str>) {
    let addr = common::start(0).await;
    for res in every_calendar_call(addr, auth).await {
        assert_eq!(res.status, 401, "Authorization {auth:?}");
        assert_eq!(res.body, common::fixture("error-401.json"));
    }
}

#[tokio::test]
async fn no_authorization_header_is_401() {
    assert_all_401(None).await;
}

#[tokio::test]
async fn a_malformed_authorization_header_is_401() {
    for auth in [
        "",
        "Bearer",
        "Bearer ",
        "Basic dXNlcjpwYXNz",
        "ya29.fake-access-token",
    ] {
        assert_all_401(Some(auth)).await;
    }
}

#[tokio::test]
async fn the_expired_token_is_401() {
    assert_all_401(Some("Bearer expired")).await;
}

#[tokio::test]
async fn any_other_bearer_token_passes() {
    let addr = common::start(0).await;
    let codes: Vec<u16> = every_calendar_call(addr, Some("Bearer ya29.fake-access-token"))
        .await
        .iter()
        .map(|r| r.status)
        .collect();
    assert_eq!(codes, vec![200, 200, 200, 204]);
}
