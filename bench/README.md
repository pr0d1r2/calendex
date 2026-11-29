# bench

The benchmark node (`bench/SPEC.md`). This file holds the detail the spec
points at: what the seed contains, what a result directory holds, the
`tests.md` columns, and each script's usage and environment. Each script's
header comment is the full reference; this is the map.

## Seed (bench:C2)

`seed.sql` loads the same rows into any build's database (root V12): 3
event types, weekly rules Monday to Friday 09:00–17:00 `Europe/Warsaw`, 200
bookings. The contract week and the weeks `booking.js` books stay empty.

## Results (bench:C4, bench:V3)

`results/<date>/` holds, per build, each run's k6 JSON summary
(`<scenario>-<n>.json`) and row (`<scenario>-<n>.row.json`), plus
`summary.md`, `machine.md` (model, CPU, cores, RAM, OS, power source at
the start and the end of the run, what else ran), `versions.md` and
`config-<build>.md` (each build's effective server settings, root C8,
including its calendar HTTP client: timeout and connection reuse). The k6 logs and the raw `.mem` and `.cpu` samples stay
local (`.gitignore`). A rerun of part of a run goes to its own directory
(`BENCH_OUT`), so the published one stays as it was. `times.tsv` gives
the start and end epoch seconds of every run and every slot step, to line
them up with other samples of the machine. `contamination.tsv` gives each of
those windows' foreign CPU and TIME_WAIT sockets (below). Builds run on their own (one
`BENCH_BUILDS` each) can be merged into one directory; `bench.sh
--summary` then rebuilds its `summary.md` and `times.tsv` from the rows.

`tests.md` (bench:V4, root V16), per build: examples, test:code LOC, suite
time serial and parallel, coverage, gate time, mutation score, flaky
reruns.

## Slot page ladder (bench:C5, bench:C6)

`slots.js` offers 25, 50, 100, 200, 400, 800, 1600, 3200 and 6400
requests/s, 30 s each after 15 s of uncounted warm-up at 20/s. The steps
up to 1600/s are the ones the first run published; 3200 and 6400 were
added on the owner's request of 2026-11-22 to find where each build tops
out. A step passes when p95 ≤ 200 ms, errors ≤ 1 % and k6 delivered
≥ 95 % of the offered rate; a step k6 could not deliver fails. Peak = the
top passing step. A peak at the top step is a lower bound, and the row
says so (`peak_lower_bound`). For a build still passing 6400/s, a bounded
extra run with higher `SLOTS_RATES` goes to its own `BENCH_OUT`.

An error is any answer but a 200, and also a 200 that carries
`id="google-notice"`: every build serves that page when its free/busy
call fails, with slots that may include busy times (root V5). Until
2026-11-29 only the status was checked, so such a page passed (bench
B4). Each step's row counts those pages as `degraded`.

`SLOTS_MAX_VUS` (2000) caps the VUs a step may hold: within the budget
2000 VUs carry 10000/s, so the cap only turns a step whose responses pile
up into a delivery failure instead of thousands more VUs.

## CPU per step (bench:C6)

k6 runs on the machine it measures. `bench.sh` samples, every
`BENCH_SAMPLE_S` seconds, the CPU time of k6's process tree, the fake
Google's, the server's tree and of every process, and gives each slot
step `k6_cpu_pct`, `fake_cpu_pct`, `server_cpu_pct` and `all_cpu_pct`
(100 = one core; the row's `cores` says how many there are). The summary's
"Slot page steps" table lists them. A step whose `all_cpu_pct` nears
`cores` × 100 had no core to spare, so k6, the fake or PostgreSQL may have
set its limit, not the server alone.

## Contamination and TIME_WAIT (bench:C6)

Other sessions on the machine are measured, not hoped away. From the
fake's start to the last run, `bench.sh` runs `contamination.sh sample`:
every `CONTAM_SAMPLE_S` (5) seconds it logs each process above 1 % CPU
(`ts|loadavg1|pid|ppid|pcpu|rss_kb|command`, `contamination.log`) and
the TCP sockets in TIME_WAIT with an end on the fake's port
(`timewait.log`). Both logs stay local: commands name local paths. After
`times.tsv`, `contamination.sh report` joins them on its windows into
`contamination.tsv`, one row per run and slot step: ticks, mean load1,
mean cores of each class, the top foreign command, TIME_WAIT mean and
max. `--summary` rebuilds it from the logs; merging phases means
appending their logs.

Classes, first match wins:

- **bench**: the command holds the worktree path (the BEAM release, the
  Go binaries, the fake, `bench.sh`), or the process is `k6`, `puma`,
  `postgres`, `solid-queue-*`, `mailpit` or `footprint` (`bench.sh`'s
  own memory sampler), or its parent in the same tick is bench;
- **claude**: the agent sessions;
- **foreign**: builds and tools outside the worktree (`rustc`, `cargo`,
  `clang`, `cc`, `ld`, build scripts, `nix`, `java`, `git`, `ruby`,
  `node`, `go` and its `compile`/`link`/`asm`, `beam.smp`, `mix`,
  `bundle`);
- **desktop**: the rest (WindowServer, Finder, browsers).

Figures are `pcpu / 100` summed per class, divided by the ticks in the
window. macOS `ps` gives a decaying average, so they guide; they do not
audit. Load average is not a contamination measure: the bench's own
runnable threads make most of it.

## Fake Google latency (bench:C7, root V13)

The bench runs the fake at 50 ms (`BENCH_FAKE_LATENCY_MS`, default 50):
that is the condition root C17 decides on. `BENCH_FAKE_LATENCY_MS=0` is
the supplementary low-latency mode, the same scenarios without the 50 ms
floor; its summary says it is supplementary. Before trusting it, load the
fake alone at the top rate:

```sh
FAKE_GOOGLE_PORT=3119 FAKE_GOOGLE_LATENCY_MS=0 fixtures/target/release/fake-google &
k6 run -e TARGET=http://localhost:3119 bench/fake_google.js
k6 run -e TARGET=http://localhost:3119 -e FAKE_NEW_CONN=1 bench/fake_google.js
```

`fake_google.js` posts the slot page's free/busy request at 1600 to
12800/s (`FAKE_RATES`); `FAKE_NEW_CONN=1` opens a new TCP connection per
request, as a client without keep-alive does.

## Builds

`BENCH_BUILDS` names any of `rails phoenix go go-fiber`, all four by
default, one at a time (bench:C3). `go-fiber` (root C1, owner
2026-11-22) is the Go core on Fiber v3 over fasthttp: port 3104,
database `calendex_bench_go_fiber`, judged as its own challenger (root
C17). It migrates with go's goose migrations, so `schema-check.sh`'s go
row stands for it. Its settings and why prefork is off:
`go/internal/web/README.md`.

## Scripts

| script | usage | environment |
|---|---|---|
| `bench.sh` | `[--smoke] [runs]` \| `--summary` | `BENCH_BUILDS`, `BENCH_SCENARIOS`, `BENCH_OUT`, `BENCH_FAKE_LATENCY_MS`, `BENCH_SAMPLE_S`, `CONTAM_SAMPLE_S`, `BENCH_COOLDOWN`, `BENCH_CLOCK` (tests: a command printing epoch seconds), and each k6 script's own variables |
| `run.sh` | `rails\|phoenix\|go\|go-fiber` | `BENCH_RESULTS`, `BENCH_CORES`, `BENCH_BOOT_TIMEOUT` |
| `stop.sh` | `rails\|phoenix\|go\|go-fiber` | `BENCH_STOP_TIMEOUT` |
| `run-race.sh` | `rails\|phoenix\|go\|go-fiber [runs]` | `RACE_OUT` |
| `run-contract.sh` | `rails\|phoenix\|go\|go-fiber [k6 run args...]` | - |
| `schema-check.sh` | `[rails\|phoenix\|go...]`, compares schemas (root V12) | - |
| `connect-calendar.sh` | `rails\|phoenix\|go\|go-fiber` | - |
| `contamination.sh` | `sample\|report <dir>` | `CONTAM_SAMPLE_S`, `CONTAM_ROOT`, `FAKE_GOOGLE_PORT` |
| `fake-google.sh` | `start [latency_ms]` \| `stop` | `BENCH_PC_PORT`, `FAKE_GOOGLE_PORT` |
| `slots.js` | k6 | `SLOTS_RATES`, `SLOTS_STEP_S`, `SLOTS_REF_RATE`, `SLOTS_WARMUP_S`, `SLOTS_MAX_VUS` |
| `booking.js` | k6 | `BOOKING_RATE`, `BOOKING_DURATION_S` |
| `race.js` | k6, 50 VUs, one slot | `CANCEL`, `RACE_DELAY_MS` |
| `liveview_join.js` | k6, Phoenix only | `LV_VUS`, `LV_RAMP_S`, `LV_HOLD_S` |
| `fake_google.js` | k6, the fake alone | `FAKE_RATES`, `FAKE_STEP_S`, `FAKE_NEW_CONN` |
| `load.js` | helpers the k6 scripts share | `P95_BUDGET_MS` |

Every k6 script reads `TARGET` (base URL) and, from `bench.sh`, `ROW_JSON`.
