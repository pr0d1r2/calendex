//! Test client: a running fake Google on an ephemeral port and a raw
//! HTTP/1.1 client over a plain TCP stream, so every test pays real HTTP
//! (fixtures:G) without a client dependency (fixtures:C1).

#![allow(dead_code)]

use std::net::SocketAddr;
use std::time::Duration;

use fake_google::Config;
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::{TcpListener, TcpStream};

pub struct Response {
    pub status: u16,
    pub headers: Vec<(String, String)>,
    pub body: Vec<u8>,
}

impl Response {
    pub fn header(&self, name: &str) -> Option<&str> {
        self.headers
            .iter()
            .find(|(k, _)| k.eq_ignore_ascii_case(name))
            .map(|(_, v)| v.as_str())
    }

    pub fn json(&self) -> serde_json::Value {
        serde_json::from_slice(&self.body).expect("response body is JSON")
    }
}

/// Starts the server with `latency_ms` added delay; returns its address.
pub async fn start(latency_ms: u64) -> SocketAddr {
    let listener = TcpListener::bind("127.0.0.1:0").await.expect("bind");
    let addr = listener.local_addr().expect("addr");
    let config = Config {
        latency: Duration::from_millis(latency_ms),
    };
    tokio::spawn(async move {
        axum::serve(listener, fake_google::app(config))
            .await
            .expect("serve");
    });
    addr
}

/// Sends one request and reads the whole response (`Connection: close`).
pub async fn send(
    addr: SocketAddr,
    method: &str,
    target: &str,
    headers: &[(&str, &str)],
    body: &[u8],
) -> Response {
    let mut stream = TcpStream::connect(addr).await.expect("connect");
    let mut head = format!(
        "{method} {target} HTTP/1.1\r\nHost: {addr}\r\nConnection: close\r\nContent-Length: {}\r\n",
        body.len()
    );
    for (k, v) in headers {
        head.push_str(&format!("{k}: {v}\r\n"));
    }
    head.push_str("\r\n");
    stream.write_all(head.as_bytes()).await.expect("write head");
    stream.write_all(body).await.expect("write body");
    let mut raw = Vec::new();
    stream.read_to_end(&mut raw).await.expect("read");
    parse(&raw)
}

/// Sends the head, holds the body back `gap`, then sends it. Returns
/// `Err` with what arrived if the server answered before the whole request
/// was in: it then closes over unread bytes and the kernel resets the
/// connection, which a `Connection: close` client sees as a lost response
/// (fixtures:V5, B2).
pub async fn send_split(
    addr: SocketAddr,
    target: &str,
    content_type: &str,
    body: &[u8],
    gap: Duration,
) -> Result<Response, Vec<u8>> {
    let mut stream = TcpStream::connect(addr).await.expect("connect");
    let head = format!(
        "POST {target} HTTP/1.1\r\nHost: {addr}\r\nConnection: close\r\nContent-Type: {content_type}\r\nContent-Length: {}\r\n\r\n",
        body.len()
    );
    stream.write_all(head.as_bytes()).await.expect("write head");
    let mut early = vec![0; 1024];
    if let Ok(n) = tokio::time::timeout(gap, stream.read(&mut early)).await {
        early.truncate(n.unwrap_or(0));
        return Err(early);
    }
    stream.write_all(body).await.expect("write body");
    let mut raw = Vec::new();
    stream.read_to_end(&mut raw).await.expect("read");
    Ok(parse(&raw))
}

pub async fn get(addr: SocketAddr, target: &str) -> Response {
    send(addr, "GET", target, &[], b"").await
}

pub async fn post_json(addr: SocketAddr, target: &str, token: &str, body: &str) -> Response {
    let auth = format!("Bearer {token}");
    send(
        addr,
        "POST",
        target,
        &[
            ("Content-Type", "application/json"),
            ("Authorization", &auth),
        ],
        body.as_bytes(),
    )
    .await
}

pub async fn post_form(addr: SocketAddr, target: &str, body: &str) -> Response {
    send(
        addr,
        "POST",
        target,
        &[("Content-Type", "application/x-www-form-urlencoded")],
        body.as_bytes(),
    )
    .await
}

/// The bytes of `fixtures/google/<name>`, as committed.
pub fn fixture(name: &str) -> Vec<u8> {
    let path = format!("{}/google/{name}", env!("CARGO_MANIFEST_DIR"));
    std::fs::read(&path).unwrap_or_else(|e| panic!("{path}: {e}"))
}

pub fn fixture_json(name: &str) -> serde_json::Value {
    serde_json::from_slice(&fixture(name)).expect("fixture is JSON")
}

fn parse(raw: &[u8]) -> Response {
    let split = raw
        .windows(4)
        .position(|w| w == b"\r\n\r\n")
        .expect("header end");
    let head = std::str::from_utf8(&raw[..split]).expect("utf-8 head");
    let mut lines = head.split("\r\n");
    let status = lines
        .next()
        .and_then(|l| l.split(' ').nth(1))
        .and_then(|s| s.parse().ok())
        .expect("status line");
    let headers: Vec<(String, String)> = lines
        .filter_map(|l| l.split_once(':'))
        .map(|(k, v)| (k.trim().to_string(), v.trim().to_string()))
        .collect();
    let rest = &raw[split + 4..];
    let chunked = headers.iter().any(|(k, v)| {
        k.eq_ignore_ascii_case("transfer-encoding") && v.eq_ignore_ascii_case("chunked")
    });
    let body = if chunked {
        dechunk(rest)
    } else {
        rest.to_vec()
    };
    Response {
        status,
        headers,
        body,
    }
}

fn dechunk(mut rest: &[u8]) -> Vec<u8> {
    let mut out = Vec::new();
    loop {
        let end = rest
            .windows(2)
            .position(|w| w == b"\r\n")
            .expect("chunk size");
        let size = usize::from_str_radix(std::str::from_utf8(&rest[..end]).expect("hex"), 16)
            .expect("chunk size hex");
        if size == 0 {
            return out;
        }
        out.extend_from_slice(&rest[end + 2..end + 2 + size]);
        rest = &rest[end + 2 + size + 2..];
    }
}
