//! fake Google: forged Calendar v3 and OAuth 2.0 endpoints served from
//! `fixtures/google/*.json` (fixtures §G, root C5).

mod calendar;
mod oauth;
pub mod time;

use std::time::Duration;

use axum::Router;
use axum::body::Body;
use axum::extract::Request;
use axum::http::{HeaderMap, StatusCode, header};
use axum::middleware::{self, Next};
use axum::response::Response;
use axum::routing::{get, patch, post};
use serde_json::{Value, json};

/// The forged responses, compiled in from `fixtures/google/` as committed.
pub mod fixture {
    use serde_json::Value;

    pub const FREEBUSY: &[u8] = include_bytes!("../google/freebusy.json");
    pub const EVENT: &[u8] = include_bytes!("../google/event.json");
    pub const ERROR_401: &[u8] = include_bytes!("../google/error-401.json");
    pub const ERROR_500: &[u8] = include_bytes!("../google/error-500.json");
    pub const TOKEN: &[u8] = include_bytes!("../google/token.json");

    pub fn freebusy() -> Value {
        serde_json::from_slice(FREEBUSY).expect("freebusy.json parses")
    }

    pub fn token() -> Value {
        serde_json::from_slice(TOKEN).expect("token.json parses")
    }

    pub fn event() -> Value {
        serde_json::from_slice(EVENT).expect("event.json parses")
    }
}

const JSON: &str = "application/json; charset=UTF-8";

/// A response with `bytes` as its JSON body.
fn bytes_response(status: StatusCode, bytes: &'static [u8]) -> Response {
    Response::builder()
        .status(status)
        .header(header::CONTENT_TYPE, JSON)
        .body(Body::from(bytes))
        .expect("static response")
}

/// `value` as pretty JSON with a final newline, as the fixtures are written.
fn json_response(status: StatusCode, value: &Value) -> Response {
    let mut body = serde_json::to_vec_pretty(value).expect("JSON serialises");
    body.push(b'\n');
    Response::builder()
        .status(status)
        .header(header::CONTENT_TYPE, JSON)
        .body(Body::from(body))
        .expect("JSON response")
}

/// Google's error envelope for a status the fixtures do not hold.
fn google_error(status: StatusCode, message: &str, reason: &str) -> Response {
    let canonical = match status {
        StatusCode::BAD_REQUEST => "INVALID_ARGUMENT",
        StatusCode::NOT_FOUND => "NOT_FOUND",
        _ => "UNKNOWN",
    };
    json_response(
        status,
        &json!({
            "error": {
                "code": status.as_u16(),
                "message": message,
                "errors": [{ "message": message, "domain": "global", "reason": reason }],
                "status": canonical,
            }
        }),
    )
}

/// No `Authorization: Bearer <token>`, or the token `expired` → 401 with
/// `error-401.json`, as Google answers (fixtures C3).
fn unauthorized(headers: &HeaderMap) -> Option<Response> {
    let token = headers
        .get(header::AUTHORIZATION)
        .and_then(|v| v.to_str().ok())
        .and_then(|v| v.strip_prefix("Bearer "))
        .map(str::trim)
        .filter(|t| !t.is_empty());
    match token {
        Some(t) if t != "expired" => None,
        _ => Some(bytes_response(StatusCode::UNAUTHORIZED, fixture::ERROR_401)),
    }
}

/// What the router needs to know.
#[derive(Clone, Debug, Default)]
pub struct Config {
    /// Fixed delay added before every response (fixtures C3, V3).
    pub latency: Duration,
}

/// The process settings read from the environment.
#[derive(Clone, Debug)]
pub struct Settings {
    pub port: u16,
    pub config: Config,
}

impl Settings {
    pub const DEFAULT_PORT: u16 = 3110;

    /// Reads `FAKE_GOOGLE_PORT` and `FAKE_GOOGLE_LATENCY_MS` through `lookup`.
    pub fn from_lookup(lookup: impl Fn(&str) -> Option<String>) -> Result<Settings, String> {
        let port = match lookup("FAKE_GOOGLE_PORT") {
            Some(v) => v
                .parse()
                .map_err(|_| format!("FAKE_GOOGLE_PORT={v} is not a port"))?,
            None => Self::DEFAULT_PORT,
        };
        let latency = match lookup("FAKE_GOOGLE_LATENCY_MS") {
            Some(v) => Duration::from_millis(
                v.parse()
                    .map_err(|_| format!("FAKE_GOOGLE_LATENCY_MS={v} is not milliseconds"))?,
            ),
            None => Duration::ZERO,
        };
        Ok(Settings {
            port,
            config: Config { latency },
        })
    }

    pub fn from_env() -> Result<Settings, String> {
        Self::from_lookup(|key| std::env::var(key).ok())
    }
}

/// The fake Google router.
pub fn app(config: Config) -> Router {
    let latency = config.latency;
    Router::new()
        .route("/calendar/v3/freeBusy", post(calendar::free_busy))
        .route(
            "/calendar/v3/calendars/primary/events",
            post(calendar::insert),
        )
        .route(
            "/calendar/v3/calendars/primary/events/{id}",
            patch(calendar::patch).delete(calendar::delete),
        )
        .route("/o/oauth2/v2/auth", get(oauth::authorize))
        .route("/token", post(oauth::token))
        .route("/revoke", post(oauth::revoke))
        .layer(middleware::from_fn(
            move |req: Request, next: Next| async move {
                let req = match whole(req).await {
                    Ok(req) => req,
                    Err(res) => return res,
                };
                delay(latency).await;
                next.run(req).await
            },
        ))
}

/// The largest request body read, as axum's own default.
const BODY_LIMIT: usize = 2 * 1024 * 1024;

/// Reads the whole request body before any handler answers (V5): a reply
/// sent over unread bytes closes into a TCP reset, and a `Connection:
/// close` client may lose the response to it (B2).
async fn whole(req: Request) -> Result<Request, Response> {
    let (parts, body) = req.into_parts();
    match axum::body::to_bytes(body, BODY_LIMIT).await {
        Ok(bytes) => Ok(Request::from_parts(parts, Body::from(bytes))),
        Err(_) => Err(Response::builder()
            .status(StatusCode::PAYLOAD_TOO_LARGE)
            .body(Body::empty())
            .expect("413")),
    }
}

/// The fixed delay before every response, errors and 404 included (V3).
async fn delay(latency: Duration) {
    if !latency.is_zero() {
        tokio::time::sleep(latency).await;
    }
}
