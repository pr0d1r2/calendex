//! `fake-google`: binds `127.0.0.1:$FAKE_GOOGLE_PORT` and serves the forged
//! Google endpoints (fixtures §I).

use std::process::ExitCode;

use fake_google::Settings;

#[tokio::main]
async fn main() -> ExitCode {
    let settings = match Settings::from_env() {
        Ok(s) => s,
        Err(e) => {
            eprintln!("fake-google: {e}");
            return ExitCode::FAILURE;
        }
    };
    let addr = ("127.0.0.1", settings.port);
    let listener = match tokio::net::TcpListener::bind(addr).await {
        Ok(l) => l,
        Err(e) => {
            eprintln!("fake-google: bind 127.0.0.1:{}: {e}", settings.port);
            return ExitCode::FAILURE;
        }
    };
    eprintln!(
        "fake-google: listening on 127.0.0.1:{}, latency {} ms",
        settings.port,
        settings.config.latency.as_millis()
    );
    if let Err(e) = axum::serve(listener, fake_google::app(settings.config)).await {
        eprintln!("fake-google: {e}");
        return ExitCode::FAILURE;
    }
    ExitCode::SUCCESS
}
