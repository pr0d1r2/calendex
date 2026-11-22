//! OAuth 2.0: authorize, token, revoke (fixtures §I).

use std::collections::HashMap;

use axum::Form;
use axum::body::Body;
use axum::extract::Query;
use axum::http::{StatusCode, header};
use axum::response::Response;
use serde_json::json;

use crate::{bytes_response, fixture, json_response};

/// The code authorize hands out and token accepts.
pub const CODE: &str = "fake-code";
/// The code for `login_hint=expired`: token gives it the access token
/// `expired`, which the calendar endpoints refuse (fixtures C3, root V10).
pub const CODE_EXPIRED: &str = "fake-code-expired";

/// GET `/o/oauth2/v2/auth` → 302 `redirect_uri?code=fake-code&state=…`:
/// the owner always consents. `login_hint=expired` → `fake-code-expired`.
pub async fn authorize(Query(q): Query<HashMap<String, String>>) -> Response {
    let (Some(_), Some(redirect)) = (q.get("client_id"), q.get("redirect_uri")) else {
        return Response::builder()
            .status(StatusCode::BAD_REQUEST)
            .header(header::CONTENT_TYPE, "text/plain; charset=utf-8")
            .body(Body::from(
                "Error 400: invalid_request\nMissing required parameter: client_id or redirect_uri\n",
            ))
            .expect("400");
    };
    let sep = if redirect.contains('?') { '&' } else { '?' };
    let code = match q.get("login_hint").map(String::as_str) {
        Some("expired") => CODE_EXPIRED,
        _ => CODE,
    };
    let mut location = format!("{redirect}{sep}code={code}");
    if let Some(state) = q.get("state") {
        location.push_str("&state=");
        location.push_str(&encode(state));
    }
    Response::builder()
        .status(StatusCode::FOUND)
        .header(header::LOCATION, location)
        .body(Body::empty())
        .expect("302")
}

/// POST `/token`: `token.json` for the fake code or any refresh token;
/// for `fake-code-expired`, the same with `access_token` `expired`.
pub async fn token(Form(f): Form<HashMap<String, String>>) -> Response {
    let get = |k: &str| f.get(k).map(String::as_str).filter(|v| !v.is_empty());
    match get("grant_type") {
        Some("authorization_code") if get("code") == Some(CODE) => {
            bytes_response(StatusCode::OK, fixture::TOKEN)
        }
        Some("authorization_code") if get("code") == Some(CODE_EXPIRED) => Response::builder()
            .status(StatusCode::OK)
            .header(header::CONTENT_TYPE, crate::JSON)
            .body(Body::from(expired_token()))
            .expect("token"),
        Some("authorization_code") => oauth_error("invalid_grant", "Malformed auth code."),
        Some("refresh_token") if get("refresh_token").is_some() => {
            bytes_response(StatusCode::OK, fixture::TOKEN)
        }
        Some("refresh_token") => oauth_error(
            "invalid_request",
            "Missing required parameter: refresh_token",
        ),
        _ => oauth_error("unsupported_grant_type", "Invalid grant_type: "),
    }
}

/// `token.json`'s bytes with the access token swapped for `expired`, so the
/// rest of the file stays byte for byte as committed.
fn expired_token() -> String {
    let token = std::str::from_utf8(fixture::TOKEN).expect("token.json is UTF-8");
    let access = fixture::token()["access_token"]
        .as_str()
        .expect("token.json access_token")
        .to_string();
    let from = format!("\"access_token\": \"{access}\"");
    assert!(token.contains(&from), "token.json writes {from}");
    token.replacen(&from, "\"access_token\": \"expired\"", 1)
}

/// POST `/revoke` → 200, empty body.
pub async fn revoke() -> Response {
    Response::builder()
        .status(StatusCode::OK)
        .body(Body::empty())
        .expect("200")
}

fn oauth_error(error: &str, description: &str) -> Response {
    json_response(
        StatusCode::BAD_REQUEST,
        &json!({ "error": error, "error_description": description }),
    )
}

/// Percent-encodes all but RFC 3986 unreserved characters.
fn encode(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for b in s.bytes() {
        if b.is_ascii_alphanumeric() || matches!(b, b'-' | b'.' | b'_' | b'~') {
            out.push(b as char);
        } else {
            out.push_str(&format!("%{b:02X}"));
        }
    }
    out
}
