# Versions: ceiling rerun (CONTAMINATED)

Run of 2026-11-22 (bench:C4, bench:V3); machine and contamination:
`machine.md`. Each phase's own generated `versions.md` and the builds'
effective server settings (`config-<build>.md`, root C8) are in
`latency50/`, `latency0/` and `latency0-go-extra/`.

| tool | version |
|---|---|
| k6 | v2.0.0 (commit/devel, go1.26.10, darwin/arm64) |
| PostgreSQL | 18.7 |
| Mailpit | 1.33.1 (go1.26.10, darwin/arm64) |
| fake Google | `fixtures/` release build, rustc 1.95.0; FAKE_GOOGLE_LATENCY_MS 50 in `latency50/`, 0 in `latency0/` and `latency0-go-extra/` |
| ruby | 3.4.12 +PRISM, YJIT (Rails 8, Puma 10 workers x 3 threads) |
| elixir | 1.19.7, OTP 28 (Phoenix release, 10 schedulers, Repo pool 10) |
| go | 1.26.10 (GOMAXPROCS 10, pgxpool 10) |

## calendex commit per phase

The builds' code is the same in every phase: between 53cf8ab and
a9718d8 only the bench harness changed (`bench/bench.sh` timestamps
and `--summary`, the contract's magic-link fix bench B2, `bench/SPEC.md`,
`bench/README.md`, bats).

| phase | commit |
|---|---|
| 50 ms Rails runs 1–5, Phoenix runs 1–3 | 53cf8ab |
| 50 ms Phoenix runs 4–5, Go runs 1–5 | 74f25d8 |
| 0 ms Rails, Phoenix | 74f25d8 |
| 0 ms Go, Go extra | a9718d8 |
| fake headroom | 53cf8ab |
