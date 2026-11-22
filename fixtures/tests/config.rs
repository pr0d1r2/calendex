//! Environment: `FAKE_GOOGLE_PORT` (default 3110, root §I) and
//! `FAKE_GOOGLE_LATENCY_MS` (default 0, root V13).

mod common;

use std::time::Duration;

use fake_google::{Config, Settings};

fn settings(vars: &[(&str, &str)]) -> Result<Settings, String> {
    Settings::from_lookup(|key| {
        vars.iter()
            .find(|(k, _)| *k == key)
            .map(|(_, v)| v.to_string())
    })
}

#[test]
fn defaults_to_port_3110_and_no_latency() {
    let s = settings(&[]).unwrap();
    assert_eq!(s.port, 3110);
    assert_eq!(s.config.latency, Duration::ZERO);
}

#[test]
fn reads_port_and_latency_from_env() {
    let s = settings(&[
        ("FAKE_GOOGLE_PORT", "4000"),
        ("FAKE_GOOGLE_LATENCY_MS", "50"),
    ])
    .unwrap();
    assert_eq!(s.port, 4000);
    assert_eq!(s.config.latency, Duration::from_millis(50));
}

#[test]
fn refuses_a_port_or_latency_that_is_not_a_number() {
    assert!(settings(&[("FAKE_GOOGLE_PORT", "x")]).is_err());
    assert!(settings(&[("FAKE_GOOGLE_LATENCY_MS", "-1")]).is_err());
}

#[test]
fn default_config_has_no_latency() {
    assert_eq!(Config::default().latency, Duration::ZERO);
}

#[tokio::test]
async fn unknown_path_is_404() {
    let addr = common::start(0).await;
    let res = common::get(addr, "/nope").await;
    assert_eq!(res.status, 404);
}
