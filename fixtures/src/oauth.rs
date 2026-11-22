//! OAuth 2.0: authorize, token, revoke (fixtures §I).

use std::collections::HashMap;

use axum::Form;
use axum::body::Body;
use axum::extract::Query;
use axum::http::{StatusCode, header};
use axum::response::Response;
use serde_json::json;

use crate::{bytes_response, fixture, json_response};

/// The one code authorize hands out and token accepts.
pub const CODE: &str = "fake-code";

/// GET `/o/oauth2/v2/auth` → 302 `redirect_uri?code=fake-code&state=…`:
/// the owner always consents.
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
    let mut location = format!("{redirect}{sep}code={CODE}");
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

/// POST `/token`: `token.json` for the fake code or any refresh token.
pub async fn token(Form(f): Form<HashMap<String, String>>) -> Response {
    let get = |k: &str| f.get(k).map(String::as_str).filter(|v| !v.is_empty());
    match get("grant_type") {
        Some("authorization_code") if get("code") == Some(CODE) => {
            bytes_response(StatusCode::OK, fixture::TOKEN)
        }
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
