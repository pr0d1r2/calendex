//! fake Google: forged Calendar v3 and OAuth 2.0 endpoints served from
//! `fixtures/google/*.json` (fixtures §G, root C5).

use std::time::Duration;

use axum::Router;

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
pub fn app(_config: Config) -> Router {
    Router::new()
}
