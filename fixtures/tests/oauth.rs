//! OAuth 2.0: authorize, token (code & refresh), revoke (fixtures §I, V1,
//! V2).

mod common;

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
