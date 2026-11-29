# Versions: 2026-11-29

Run of 2026-11-29 (bench:C4, bench:V3); machine and contamination:
`machine.md`, `contamination.md`. Each phase's generated `versions.md`
is in its directory. The builds' effective server settings are in
`config-<build>.md` here (root C8; written by `bench/run.sh` for
`latency50/`) and in each phase directory. Within a build they differ
only in the time written and in the fake's measured latency.

| tool | version |
|---|---|
| k6 | v2.0.0 (commit/devel, go1.26.10, darwin/arm64) |
| PostgreSQL | 18.7 |
| Mailpit | 1.33.1 (go1.26.10, darwin/arm64) |
| fake Google | `fixtures/` release build, rustc 1.95.0; FAKE_GOOGLE_LATENCY_MS 50 in `latency50*/`, 0 in `latency0*/` |
| ruby | 3.4.12 +PRISM, YJIT (Rails 8, Puma 10 workers × 3 threads) |
| elixir | 1.19.7, OTP 28 (Phoenix release, 10 schedulers, Repo pool 10) |
| go | 1.26.10 (GOMAXPROCS 10, pgxpool 10); go-fiber: Fiber v3.7.0 on fasthttp v1.78.0, prefork off |

## calendex commit per phase

Builds' code is the same in every phase. Since the 2026-11-22 run it
includes Go's calendar client fix (go calendar V4/B1: the transport
keeps every idle connection per host) and the chi handlers refactored
into transport-neutral functions shared with Fiber (root T16). Between
6aadac7 and 9e4edca only `bench/bench.sh` changed.

| phase | commit |
|---|---|
| `latency50/`: rails, phoenix, go, go-fiber slots | 6aadac7 |
| `latency50/`: go-fiber booking, race | 9e4edca |
| `latency50-go-extra/`, `latency0/`, `latency0-go-extra/` | 9e4edca |
