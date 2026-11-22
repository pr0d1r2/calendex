# Machine: ceiling rerun (CONTAMINATED)

**CONTAMINATED.** Other sessions on this machine compiled during the
measured runs: nix-daemon builds (rustc at `-j 10`, clang, a cargo
vendor copy), git at up to ~190 % CPU, a foreign ruby, nix evaluations.
The numbers here show where each build's ceiling lies; they must not
decide root C17. Owner decision, 2026-11-22: finish as planned, label
it contaminated.

| item | value |
|---|---|
| model | Mac16,12, Apple M4 |
| cores | 10 (4 performance, 6 efficiency) |
| RAM | 16 GiB |
| OS | macOS 26.7.2 (25.6.0) |
| power | AC, battery 79 %, not charging; Low Power Mode off |
| thermal | `pmset -g therm`: no thermal, performance or CPU power warning recorded, before every phase |
| memory | `memory_pressure`: 39–49 % free at each phase boundary |
| services | PostgreSQL 18.7 and Mailpit under the main checkout's process-compose; the fake Google from `bench/fake-google.sh start <ms>` for each phase, handed back to process-compose's 0 ms fake on 3110 after each |
| load generator | k6 v2.0.0 on the same machine; its CPU per step is in every slot row (bench:C6) |
| desktop | up throughout: Finder at ~90–100 % of one core for long stretches, fseventsd up to ~100 %, WindowServer ~15–20 %, iTerm ~10 %, XprotectService, sysmond |

## Timeline

Times CET, 2026-11-22. Epoch seconds of every run and slot step:
`latency50/times.tsv`, `latency0/times.tsv`, `latency0-go-extra/times.tsv`.

| phase | from | to | load average before (1, 5, 15 min) | after | foreign activity seen (30 s samples, top 6 by CPU) |
|---|---|---|---|---|---|
| fake headroom (`fake-headroom/`) | 07:55 | 08:00 | 1.99, 2.26, 2.15 | 3.49, 2.90, 2.46 | none seen |
| first attempt, aborted | 08:00 | 08:12 | 2.64, 2.75, 2.42 | 13.07, 12.07, 7.69 | nix-daemon build of a Rust PostgreSQL extension (rustc `-j 10`) from ~08:08; partial results discarded |
| 50 ms Rails, runs 1–5 | 08:16 | 08:41 | 2.25, 7.02, 6.48 | - | nix evaluations (`nix` up to 65 %, nix-daemon up to 49 %) 08:24–08:33 |
| 50 ms Phoenix, runs 1–3 | 08:41 | 08:56 | - | - | none in the samples |
| 50 ms Phoenix, run 4 (aborted at 08:59, discarded) | 08:56 | 08:59 | - | 10–15 | nix-daemon, git ~190 %, clang from 08:57 |
| pause, harness change | 08:59 | 09:08 | - | - | the foreign build continued |
| 50 ms Phoenix, runs 4–5 | 09:08 | 09:18 | **32.09, 21.31, 14.96** | - | rustc build 09:08–09:19 (several rustc at up to ~100 % each) |
| 50 ms Go, runs 1–5 | 09:18 | 09:43 | **23.33, 17.94, 15.29** | 4.23, 3.51, 5.50 | rustc until 09:19, nix-daemon until 09:30 |
| 0 ms Rails, Phoenix (all scenarios) | 09:44 | 10:47 | 4.23, 3.51, 5.50 | - | a foreign ruby 3.4.11 at 10:02 (32 %); load1 up to 21 during Phoenix's top steps (Phoenix's own) |
| 0 ms Go (all scenarios) | 10:47 | 11:20 | - | 1.42, 1.72, 2.30 | git-remote-https at 10:58 (22 %) |
| fake alone at 12800–25600/s, then 0 ms Go extra (6400–25600/s) | 11:21 | 11:32 | 1.42, 1.72, 2.30 | 4.94, 4.62, 3.60 | none seen |

The first attempt (08:00–08:12) and Phoenix's first run 4 (08:56–08:59)
were stopped when the foreign builds appeared, and their partial results
were discarded. After the owner's decision the rest ran as planned,
contamination or not. Phoenix's 50 ms runs 4–5 ran in their own session
(`bench.sh 2`, renumbered 4 and 5 in `latency50/phoenix/`); Go's 50 ms
runs, Go's 0 ms runs and the Go extra also each ran in their own
session. `latency50/` and `latency0/` were merged from these sessions
and their `summary.md` rebuilt with `bench.sh --summary`.

## What else ran

- No build or test suite of this worker ran while measuring. The three
  builds were built first (`bench/bench.sh --smoke`, before 07:55), and
  each `bench/run.sh` inside the bench only re-ran its own
  production build before its first run, as in the published bench.
- The memory sampler (`footprint`, 1 s) and the CPU sampler (`ps -A`,
  1 s) ran during every run (bench:T7, bench:C6). This worker's
  watchdog (`ps` top-6 every 30 s) and a TIME_WAIT counter (`netstat`
  every 5 s, from 09:22) ran too.
- Other worktrees and Claude sessions existed on the machine and were
  not under this worker's control.
