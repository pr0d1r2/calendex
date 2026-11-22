# Machine

Bench run of 2026-11-22 (bench:C4, bench:V3).

| item | value |
|---|---|
| model | Mac16,12 |
| CPU | Apple M4 |
| cores | 10 (4 performance, 6 efficiency) |
| RAM | 16 GiB |
| OS | macOS 26.7.2 (25.6.0) |
| power | AC Power |
| load generator | k6 on the same machine as the server, PostgreSQL, Mailpit and the fake Google |

## State during the run

Recorded before measuring (2026-11-22 15:02 CET) and checked after
(04:14 CET); the bench ran 02:55–04:14, Rails, then Phoenix, then Go.

| item | value |
|---|---|
| power | on AC (battery 79 %, not charging); Low Power Mode off (`pmset -g`: `lowpowermode 0`) |
| thermal | `pmset -g therm`: no thermal, performance or CPU power warning recorded |
| memory | `memory_pressure`: 44 % free before the run |
| services | PostgreSQL 18 and Mailpit under process-compose (one server each); the fake Google from `bench/fake-google.sh start 50` |
| other servers, builds, tests | none: this was the only worker; no other calendex server listened on 3101–3103, no build or test suite ran during the run (the setup steps ran before it, the suites after it) |
| desktop session | stayed up and was not under the bench's control: before the run load average 4.6–5.3 with a Safari web-content process at ~60 % of one core, WindowServer ~29 %, an aerial wallpaper ~13 %, iTerm ~11 %, Claude CLI sessions ~20 %; after the run load average 1.7–2.3 (Safari ~10 %) |
| load generator | k6 on the same machine as the server, PostgreSQL, Mailpit and the fake Google |
| memory sampler | `footprint` over the server tree every 1 s: ~0.1 s wall, ~0.45 s CPU per sample on Rails' 15-process tree (measured once during the run), less on Phoenix's and Go's single process |
| uncommitted changes | `versions.md` says "+ uncommitted changes": only `bench/parity.md` (text) was edited in the worktree during the run; no code, script or config |
