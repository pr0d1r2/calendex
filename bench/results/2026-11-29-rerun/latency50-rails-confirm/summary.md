# Bench summary

Rebuilt from the rows in this directory (`bench.sh --summary`, bench:T4,
bench:V3); runs of 2026-11-29: the dates in the rows and configs.

- machine: Mac16,12, Apple M4, 10 cores, macOS 26.7.2: `machine.md`
- versions: `versions.md`; server settings: `config-<build>.md` (root C8)
- fake Google latency 50 ms (root V13); calendar connected (bench:T6)
- 3 run(s) per scenario per build, one build running at a time (bench:C3)
- p95 budget for peak throughput: 200 ms (bench:C5)
- scenarios: slots booking race
- slot page rates: 50,200,400/s, 30 s each after 15 s uncounted warm-up at 20/s; latency at 50/s
- booking: 5/s for 30 s

Each cell: median (min-max) over the runs. Memory: physical footprint
of the server's process tree (macOS `footprint`, "Summary Footprint" over
every pid in the tree; shared pages counted once), sampled every 1 s;
max = highest sample during the run (bench:T7).

## Slot page (`slots.js`), latency at 50/s

| build | runs | p50 ms | p95 ms | p99 ms | max throughput /s | peak within budget /s | errors % | memory max MiB | peak at top step (lower bound) |
|---|---|---|---|---|---|---|---|---|---|
| rails | 3 | 61.5 (61.4-61.7) | 67.8 (67-83.5) | 74.3 (74.3-126) | 397 (395-398) | 200 (200-200) | 0 (0-0) | 1895 (1871-1907) | 0 of 3 |

## Slot page steps

Every step of every run; "passed" counts the runs whose step met bench:C5.
errors %: non-200 or degraded pages; degraded: 200s with `#google-notice` (bench B4).
CPU: 100 % = one core (bench:C6).

| build | rate /s | p95 ms | delivered /s | errors % | degraded | passed | k6 CPU % | fake CPU % | server CPU % | all processes CPU % |
|---|---|---|---|---|---|---|---|---|---|---|
| rails | 50 | 67.8 (67-83.5) | 50 (50-50) | 0 (0-0) | 0 (0-0) | 3 of 3 | 1.8 (1.8-1.8) | 0.8 (0.8-0.9) | 39.1 (39-53.9) | 138 (127-143) |
| rails | 200 | 75.2 (74.5-75.9) | 200 (200-200) | 0 (0-0) | 0 (0-0) | 3 of 3 | 5.5 (5.5-5.5) | 2.4 (2.4-2.5) | 140 (139-141) | 225 (225-227) |
| rails | 400 | 422 (375-606) | 397 (395-398) | 0 (0-0) | 0 (0-0) | 0 of 3 | 14 (13.6-14.3) | 6.2 (6.2-6.2) | 335 (334-338) | 443 (438-490) |

## Single booking (`booking.js`)

| build | runs | POST p50 ms | POST p95 ms | POST p99 ms | flow p95 ms | bookings /s | errors % | memory max MiB |
|---|---|---|---|---|---|---|---|---|
| rails | 3 | 66.5 (64.3-68.5) | 93.1 (80.4-154) | 109 (101-224) | 161 (149-238) | 5 (5-5) | 0 (0-0) | 1976 (1961-1982) |

## 50-way race (`race.js`)

| build | runs | POST p50 ms | POST p95 ms | POST p99 ms | 303 | 409 | other | errors % | memory max MiB |
|---|---|---|---|---|---|---|---|---|---|
| rails | 3 | 128 (127-172) | 181 (180-252) | 187 (185-311) | 1 (1-1) | 49 (49-49) | 0 (0-0) | 0 (0-0) | 1992 (1990-1993) |
