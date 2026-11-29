# Versions

Bench run of 2026-11-29 (bench:C4, bench:V3). Each build's stack and server
settings: `config-<build>.md` beside this file (root C8).

| tool | version |
|---|---|
| calendex commit | 6aadac7 (rails, phoenix, go; go-fiber slots), 9e4edca (go-fiber booking, race); between them only `bench/bench.sh` changed |
| k6 | k6 v2.0.0 (commit/devel, go1.26.10, darwin/arm64) |
| PostgreSQL | 18.7 |
| Mailpit | mailpit 1.33.1 compiled with go1.26.10 on darwin/arm64 |
| fake Google | fixtures/ (Rust, rustc 1.95.0 (59807616e 2026-04-14) (built from a source tarball)), FAKE_GOOGLE_LATENCY_MS=50 |
| ruby | ruby 3.4.12 (2026-10-23 revision 366f5fdc00) +PRISM [arm64-darwin25] |
| elixir | Elixir 1.19.7 (compiled with Erlang/OTP 28) |
| go | go version go1.26.10 darwin/arm64 |
