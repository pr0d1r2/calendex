# Bench summary

**CONTAMINATED** (`../machine.md`): the bounded extra run for Go, which
still passed 6400/s at fake 0 ms (supplementary, bench:C7); it does not
decide root C17.

Run of 2026-11-22 (bench:T4, bench:V3).

- machine: Mac16,12, Apple M4, 10 cores, macOS 26.7.2: `machine.md`
- versions: `versions.md`; server settings: `config-<build>.md` (root C8)
- fake Google latency 0 ms (root V13): supplementary, root C17 decides at 50 ms (bench:C7); calendar connected (bench:T6)
- 5 run(s) per scenario per build, one build running at a time (bench:C3)
- p95 budget for peak throughput: 200 ms (bench:C5)
- scenarios: slots
- slot page rates: 6400,12800,25600/s, 30 s each after 15 s uncounted warm-up at 20/s; latency at 50/s

Each cell: median (min-max) over the runs. Memory: physical footprint
of the server's process tree (macOS `footprint`, "Summary Footprint" over
every pid in the tree; shared pages counted once), sampled every 1 s;
max = highest sample during the run (bench:T7).

## Slot page (`slots.js`)

| build | runs | p50 ms | p95 ms | p99 ms | max throughput /s | peak within budget /s | errors % | memory max MiB | peak at top step (lower bound) |
|---|---|---|---|---|---|---|---|---|---|
| go | 5 | 0.3 (0.3-0.4) | 1.5 (1.3-2.1) | 12.7 (12.3-13.7) | 6400 (6400-6400) | 6400 (6400-6400) | 2.8 (2.6-4.6) | 236 (226-239) | 0 of 5 |

## Slot page steps

Every step of every run; "passed" counts the runs whose step met bench:C5.
CPU: 100 % = one core (bench:C6).

| build | rate /s | p95 ms | delivered /s | passed | k6 CPU % | fake CPU % | server CPU % | all processes CPU % |
|---|---|---|---|---|---|---|---|---|
| go | 6400 | 1.5 (1.3-2.1) | 6400 (6400-6400) | 5 of 5 | 80.5 (78.8-81.2) | 20.6 (19.9-21.4) | 187 (181-191) | 365 (360-385) |
| go | 12800 | 1831 (1552-2810) | 2269 (2244-2349) | 0 of 5 | 68.4 (63.8-81.7) | 7.4 (6.6-9) | 141 (121-151) | 275 (264-293) |
| go | 25600 | 1507 (1456-1593) | 2076 (1987-2093) | 0 of 5 | 57.9 (55.2-58.5) | 7.8 (7-8) | 161 (157-167) | 299 (292-312) |
