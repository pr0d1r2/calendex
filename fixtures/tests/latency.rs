//! `FAKE_GOOGLE_LATENCY_MS` adds a fixed delay, ± 5 ms (fixtures C3, V3).

mod common;

use std::time::{Duration, Instant};

/// The fastest of five round trips: scheduling noise only ever adds time.
async fn fastest(latency_ms: u64, method: &str, path: &str, token: &str) -> Duration {
    let addr = common::start(latency_ms).await;
    let auth = format!("Bearer {token}");
    let mut best = Duration::MAX;
    for _ in 0..5 {
        let t = Instant::now();
        common::send(addr, method, path, &[("Authorization", &auth)], b"").await;
        best = best.min(t.elapsed());
    }
    best
}

fn assert_near(got: Duration, want_ms: u64) {
    let want = Duration::from_millis(want_ms);
    let slack = Duration::from_millis(5);
    assert!(
        got + slack >= want && got <= want + slack,
        "took {got:?}, want {want:?} ± 5 ms"
    );
}

#[tokio::test]
async fn no_latency_by_default() {
    assert_near(fastest(0, "POST", "/revoke", "t").await, 0);
}

#[tokio::test]
async fn latency_delays_a_success() {
    assert_near(fastest(60, "POST", "/revoke", "t").await, 60);
}

#[tokio::test]
async fn latency_delays_an_error_too() {
    let path = "/calendar/v3/calendars/primary/events/abc123def456";
    assert_near(fastest(40, "DELETE", path, "expired").await, 40);
}
