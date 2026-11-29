//! The server answers only once the whole request is in (fixtures:V5): a
//! reply over an unread body closes into a TCP reset, which a client may
//! see before the response (B2, the `revoke_is_200` flake).

mod common;

use std::time::Duration;

const GAP: Duration = Duration::from_millis(50);
const FORM: &str = "application/x-www-form-urlencoded";
const JSON: &str = "application/json";

async fn waits_for_the_body(target: &str, content_type: &str, body: &str) -> u16 {
    let addr = common::start(0).await;
    match common::send_split(addr, target, content_type, body.as_bytes(), GAP).await {
        Ok(res) => res.status,
        Err(early) => panic!(
            "{target} answered before its body arrived: {:?}",
            String::from_utf8_lossy(&early)
        ),
    }
}

#[tokio::test]
async fn revoke_waits_for_the_body() {
    let status = waits_for_the_body("/revoke", FORM, "token=1%2F%2Ffake-refresh-token").await;
    assert_eq!(status, 200);
}

#[tokio::test]
async fn token_waits_for_the_body() {
    let status = waits_for_the_body("/token", FORM, "grant_type=password").await;
    assert_eq!(status, 400);
}

#[tokio::test]
async fn free_busy_401_waits_for_the_body() {
    let status = waits_for_the_body("/calendar/v3/freeBusy", JSON, "{}").await;
    assert_eq!(status, 401);
}

#[tokio::test]
async fn an_unknown_path_waits_for_the_body() {
    let status = waits_for_the_body("/nowhere", JSON, "{}").await;
    assert_eq!(status, 404);
}
