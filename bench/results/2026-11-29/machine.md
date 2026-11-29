# Machine: 2026-11-29

**CLEAN** (`contamination.md`): no foreign build or tool used the CPU
during any published run. The owner checked that the machine was quiet
before the run (load about 1.7), and no other agent of this session ran
meanwhile.

| item | value |
|---|---|
| model | Mac16,12, Apple M4 |
| cores | 10 (4 performance, 6 efficiency) |
| RAM | 16 GiB |
| OS | macOS 26.7.2 (25.6.0) |
| power | AC for every published run (one unplug, below); Low Power Mode off |
| thermal | `pmset -g therm`: no thermal, performance or CPU power warning recorded, before and after every phase |
| memory | `memory_pressure`: 35–44 % free at each phase boundary |
| services | PostgreSQL 18.7 and Mailpit under the main checkout's process-compose. The fake Google was started by `bench/fake-google.sh start <ms>` for each phase and handed back to process-compose's 0 ms fake on 3110 after each. |
| load generator | k6 v2.0.0 on the same machine. Its CPU per step is in every slot row (bench:C6). |
| ephemeral ports | `net.inet.ip.portrange` 49152–65535 (16,384), `net.inet.tcp.msl` 15000 (TIME_WAIT 30 s) |
| desktop | up throughout: WindowServer, iTerm, the aerial wallpaper, Signal. Mean 0.3–0.7 cores per run (`contamination.md`). |

## Timeline

Times CET, 2026-11-29. Epoch seconds of every run and slot step:
`times.tsv` (all phases) and each phase's own `times.tsv`.

| phase | from | to | load (1, 5, 15 min) before | after | notes |
|---|---|---|---|---|---|
| gate (`hk check --all`) for the sampler commit | - | 10:26 | - | 4.65, 6.55, 4.22 | before any measurement |
| `latency50/`, all builds, all scenarios | 10:26 | 12:24 | 4.65, 6.55, 4.22 (the gate's tail) | 2.56, 2.72, 2.73 | stopped with exit 2 at go-fiber's first booking run: harness bug, below |
| gate + fix commit 9e4edca | 12:25 | 12:28 | - | - | between phases |
| go-fiber booking & race at 50 ms, merged into `latency50/` | 12:29 | 12:34 | 3.44, 3.70, 3.18 | 1.08, 2.03, 2.55 | |
| `latency50-go-extra/`: go | 12:34 | 12:45 | 1.95, 2.13, 2.57 | - | AC |
| (go-fiber 50 ms extra, first attempt, set aside) | 12:45 | 12:54 | - | 12.57, 12.96, 10.42 | **on battery from 12:46:12** (`pmset -g log`), from the end of run 1 |
| (0 ms phase, first attempt, discarded) | 12:54 | 12:56 | - | - | started on battery; stopped during Rails slots run 1, servers stopped and fake handed back |
| waiting for AC | 12:56 | 13:22 | - | - | AC back at 13:22:00 (battery 64 %) |
| `latency0/`, all builds, all scenarios | 13:22 | 15:24 | 2.08, 2.02, 3.05 | 1.26, 2.00, 2.50 | AC throughout |
| `latency0-go-extra/` | 15:24 | 15:44 | 1.26, 1.96, 2.48 | 13.20, 12.21, 9.65 | AC; the "after" load is the bench's own 25600/s step |
| go-fiber 50 ms extra on AC, merged into `latency50-go-extra/` | 15:44 | 15:54 | 13.20, 12.21, 9.65 | 12.38, 12.88, 11.15 | AC |

Load average is not a contamination measure. The bench's own runnable
threads (BEAM schedulers, Puma, k6 at 25600/s) make up the double-digit
figures (`contamination.md`).

## Harness bug found by this run

`bench.sh` deleted booking.js's rows in `calendex_bench_go-fiber`, but
`bench/run.sh` names go-fiber's database `calendex_bench_go_fiber`.
go-fiber had never been through the booking scenario in a full bench.
psql failed and `set -e` ended the 50 ms phase after go-fiber's five
slot runs. Commit 9e4edca fixes it, test first. go-fiber's booking and
race runs at 50 ms then ran in their own session, five each, and were
merged into `latency50/`. The phase summary was rebuilt with
`bench.sh --summary`. No build's code changed between the two commits.

## Power

The machine left AC at 12:46:12, near the end of go-fiber's first
50 ms extra run, and was back at 13:22:00. Apple silicon on battery
without Low Power Mode does not throttle as such, but the bench's
condition is AC. So:

- go's 50 ms extra (runs 1–5, 12:34–12:45) ran on AC and stands;
- go-fiber's 50 ms extra was rerun in full on AC (15:44–15:54), and
  those five runs are the published ones. The battery runs reached the
  same verdict (6400/s passes 5 of 5, 12800/s fails 5 of 5), and
  their rows stay local;
- the first 0 ms attempt was stopped within a minute and discarded.

## What else ran

- No build or test suite of this worker ran while measuring. Each
  `bench/run.sh` re-ran its build's production build before that
  build's first run, as in every bench.
- The bench's own samplers ran throughout: memory (`footprint`, 1 s),
  CPU (`ps -A`, 1 s), and the contamination sampler (`ps` and `netstat`,
  5 s). Their CPU counts as bench.
- Other Claude sessions were open but idle: at most 0.17 cores in any
  window (`contamination.md`).
