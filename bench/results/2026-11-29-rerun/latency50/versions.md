# Versions

Bench run of 2026-11-29 (bench:C4, bench:V3). Each build's stack and server
settings: `config-<build>.md` beside this file (root C8).

| tool | version |
|---|---|
| calendex commit | 6abaf73 |
| k6 | k6 v2.0.0 (commit/devel, go1.26.10, darwin/arm64) |
| PostgreSQL | 18.7 |
| Mailpit | mailpit 1.33.1 compiled with go1.26.10 on darwin/arm64 |
| fake Google | fixtures/ (Rust, rustc 1.95.0 (59807616e 2026-04-14) (built from a source tarball)), FAKE_GOOGLE_LATENCY_MS=50 |
| ruby | ruby 3.4.12 (2026-10-23 revision 366f5fdc00) +PRISM [arm64-darwin25] (corrected, below) |
| elixir | Elixir 1.19.7 (compiled with Erlang/OTP 28) (corrected, below) |
| go | go version go1.26.10 darwin/arm64 (corrected, below) |

Corrected by hand: a `nix-collect-garbage` outside the bench (01:00-01:01
CET, `../machine.md`) removed the dev shell's toolchain paths before
`bench.sh` wrote this file at the end of the phase, so it read the
system ruby and no elixir or go. The Phoenix release itself was built
and started before the collection: its versions are in
`config-phoenix.md`. The values above are the dev shell's, as every
later phase recorded them.
