//! OAuth 2.0: authorize, token (code & refresh), revoke (fixtures §I, V1,
//! V2); the code `fake-code-expired` hands out the access token `expired`,
//! so a build can test refresh-then-retry (root V10).

mod common;

const FREEBUSY: &str = "/calendar/v3/freeBusy";
const WINDOW: &str = r#"{"timeMin":"2026-01-05T00:00:00Z","timeMax":"2026-01-12T00:00:00Z"}"#;

#[tokio::test]
async fn authorize_redirects_back_with_the_fake_code_and_state() {
    let addr = common::start(0).await;
    let res = common::get(
        addr,
        "/o/oauth2/v2/auth?client_id=cid&redirect_uri=http%3A%2F%2Flocalhost%3A3101%2Foauth%2Fcallback&response_type=code&state=s%2F1+2&scope=x",
    )
    .await;
    assert_eq!(res.status, 302);
    assert_eq!(
        res.header("location"),
        Some("http://localhost:3101/oauth/callback?code=fake-code&state=s%2F1%202")
    );
}

#[tokio::test]
async fn authorize_keeps_a_query_the_redirect_uri_already_has() {
    let addr = common::start(0).await;
    let res = common::get(
        addr,
        "/o/oauth2/v2/auth?client_id=cid&redirect_uri=http%3A%2F%2Flocalhost%2Fcb%3Fa%3D1&state=xyz",
    )
    .await;
    assert_eq!(
        res.header("location"),
        Some("http://localhost/cb?a=1&code=fake-code&state=xyz")
    );
}

#[tokio::test]
async fn authorize_without_redirect_uri_or_client_id_is_400() {
    let addr = common::start(0).await;
    let res = common::get(addr, "/o/oauth2/v2/auth?client_id=cid&state=xyz").await;
    assert_eq!(res.status, 400);
    let res = common::get(
        addr,
        "/o/oauth2/v2/auth?redirect_uri=http%3A%2F%2Fx&state=xyz",
    )
    .await;
    assert_eq!(res.status, 400);
}

#[tokio::test]
async fn code_exchange_returns_the_token_fixture_bytes() {
    let addr = common::start(0).await;
    let body = "grant_type=authorization_code&code=fake-code&client_id=cid&client_secret=sec&redirect_uri=http%3A%2F%2Fx";
    let res = common::post_form(addr, "/token", body).await;
    assert_eq!(res.status, 200);
    assert!(
        res.header("content-type")
            .unwrap()
            .starts_with("application/json")
    );
    assert_eq!(res.body, common::fixture("token.json"));
}

#[tokio::test]
async fn refresh_returns_the_token_fixture_bytes() {
    let addr = common::start(0).await;
    let body = "grant_type=refresh_token&refresh_token=1%2F%2Ffake-refresh-token&client_id=cid&client_secret=sec";
    let res = common::post_form(addr, "/token", body).await;
    assert_eq!(res.status, 200);
    assert_eq!(res.body, common::fixture("token.json"));
}

#[tokio::test]
async fn a_wrong_code_is_invalid_grant() {
    let addr = common::start(0).await;
    let res = common::post_form(addr, "/token", "grant_type=authorization_code&code=nope").await;
    assert_eq!(res.status, 400);
    assert_eq!(res.json()["error"], "invalid_grant");
}

#[tokio::test]
async fn a_refresh_without_a_token_is_invalid_request() {
    let addr = common::start(0).await;
    let res = common::post_form(addr, "/token", "grant_type=refresh_token").await;
    assert_eq!(res.status, 400);
    assert_eq!(res.json()["error"], "invalid_request");
}

#[tokio::test]
async fn another_grant_type_is_unsupported() {
    let addr = common::start(0).await;
    let res = common::post_form(addr, "/token", "grant_type=password").await;
    assert_eq!(res.status, 400);
    assert_eq!(res.json()["error"], "unsupported_grant_type");
}

#[tokio::test]
async fn revoke_is_200() {
    let addr = common::start(0).await;
    let res = common::post_form(addr, "/revoke", "token=1%2F%2Ffake-refresh-token").await;
    assert_eq!(res.status, 200);
}

#[tokio::test]
async fn authorize_passes_login_hint_expired_as_the_expired_code() {
    let addr = common::start(0).await;
    let res = common::get(
        addr,
        "/o/oauth2/v2/auth?client_id=cid&redirect_uri=http%3A%2F%2Fx%2Fcb&state=s&login_hint=expired",
    )
    .await;
    assert_eq!(
        res.header("location"),
        Some("http://x/cb?code=fake-code-expired&state=s")
    );
    let res = common::get(
        addr,
        "/o/oauth2/v2/auth?client_id=cid&redirect_uri=http%3A%2F%2Fx%2Fcb&state=s&login_hint=owner%40example.com",
    )
    .await;
    assert_eq!(
        res.header("location"),
        Some("http://x/cb?code=fake-code&state=s")
    );
}

#[tokio::test]
async fn the_expired_code_gives_token_json_with_the_expired_access_token() {
    let addr = common::start(0).await;
    let res = common::post_form(
        addr,
        "/token",
        "grant_type=authorization_code&code=fake-code-expired",
    )
    .await;
    assert_eq!(res.status, 200);
    let fixture = String::from_utf8(common::fixture("token.json")).unwrap();
    let want = fixture.replace(
        r#""access_token": "ya29.fake-access-token""#,
        r#""access_token": "expired""#,
    );
    assert_ne!(want, fixture);
    assert_eq!(String::from_utf8(res.body).unwrap(), want);
}

#[tokio::test]
async fn refresh_then_retry_succeeds() {
    let addr = common::start(0).await;
    let token = |res: common::Response| res.json()["access_token"].as_str().unwrap().to_string();
    let expired = token(
        common::post_form(
            addr,
            "/token",
            "grant_type=authorization_code&code=fake-code-expired",
        )
        .await,
    );
    let first = common::post_json(addr, FREEBUSY, &expired, WINDOW).await;
    assert_eq!(first.status, 401);
    let fresh = token(
        common::post_form(
            addr,
            "/token",
            "grant_type=refresh_token&refresh_token=1%2F%2Ffake-refresh-token",
        )
        .await,
    );
    let retry = common::post_json(addr, FREEBUSY, &fresh, WINDOW).await;
    assert_eq!(retry.status, 200);
}
