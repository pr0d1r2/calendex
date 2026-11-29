# Bench summary

Rebuilt from the rows in this directory (`bench.sh --summary`, bench:T4,
bench:V3); runs of 2026-11-29: the dates in the rows and configs.

- machine: Mac16,12, Apple M4, 10 cores, macOS 26.7.2: `machine.md`
- versions: `versions.md`; server settings: `config-<build>.md` (root C8)
- fake Google latency 50 ms (root V13); calendar connected (bench:T6)
- 3 run(s) per scenario per build, one build running at a time (bench:C3)
- p95 budget for peak throughput: 200 ms (bench:C5)
- scenarios: slots booking race
- slot page rates: 50,6400,12800/s, 30 s each after 15 s uncounted warm-up at 20/s; latency at 50/s
- booking: 5/s for 30 s

Each cell: median (min-max) over the runs. Memory: physical footprint
of the server's process tree (macOS `footprint`, "Summary Footprint" over
every pid in the tree; shared pages counted once), sampled every 1 s;
max = highest sample during the run (bench:T7).

## Slot page (`slots.js`), latency at 50/s

| build | runs | p50 ms | p95 ms | p99 ms | max throughput /s | peak within budget /s | errors % | memory max MiB | peak at top step (lower bound) |
|---|---|---|---|---|---|---|---|---|---|
| go | 3 | 54.3 (54.2-54.4) | 56 (55.9-56.1) | 56.5 (56.5-56.7) | 11159 (11102-11253) | 6400 (6400-6400) | 0 (0-0) | 223 (222-238) | 0 of 3 |
| go-fiber | 3 | 54.3 (54.2-54.3) | 56 (56-56) | 56.7 (56.5-56.7) | 11652 (11648-11889) | 6400 (6400-6400) | 0 (0-0) | 230 (229-240) | 0 of 3 |

## Slot page steps

Every step of every run; "passed" counts the runs whose step met bench:C5.
errors %: non-200 or degraded pages; degraded: 200s with `#google-notice` (bench B4).
CPU: 100 % = one core (bench:C6).

| build | rate /s | p95 ms | delivered /s | errors % | degraded | passed | k6 CPU % | fake CPU % | server CPU % | all processes CPU % |
|---|---|---|---|---|---|---|---|---|---|---|
| go | 50 | 56 (55.9-56.1) | 50 (50-50) | 0 (0-0) | 0 (0-0) | 3 of 3 | 3.4 (3.2-3.6) | 1 (1-1) | 6.3 (6.1-6.8) | 90.9 (90.6-93.2) |
| go | 6400 | 54 (53.9-54.3) | 6400 (6400-6400) | 0 (0-0) | 0 (0-0) | 3 of 3 | 98.9 (98.2-99.5) | 24.7 (24.7-25.6) | 219 (218-222) | 478 (467-481) |
| go | 12800 | 229 (227-230) | 11159 (11102-11253) | 0 (0-0) | 0 (0-0) | 0 of 3 | 191 (190-192) | 49.3 (49.2-49.3) | 433 (433-434) | 899 (899-900) |
| go-fiber | 50 | 56 (56-56) | 50 (50-50) | 0 (0-0) | 0 (0-0) | 3 of 3 | 3.3 (3.2-4.2) | 1 (1-1) | 5.9 (5.8-6) | 90.8 (90.6-92.9) |
| go-fiber | 6400 | 53.8 (53.4-53.9) | 6400 (6398-6400) | 0 (0-0) | 0 (0-0) | 3 of 3 | 97.1 (96.5-97.4) | 24.4 (24.1-24.4) | 199 (199-202) | 448 (441-450) |
| go-fiber | 12800 | 213 (204-215) | 11652 (11648-11889) | 0 (0-0) | 0 (0-0) | 0 of 3 | 199 (197-199) | 52 (51.7-52.7) | 413 (409-415) | 896 (896-897) |

## Single booking (`booking.js`)

| build | runs | POST p50 ms | POST p95 ms | POST p99 ms | flow p95 ms | bookings /s | errors % | memory max MiB |
|---|---|---|---|---|---|---|---|---|
| go | 3 | 56.7 (56.6-56.9) | 59.2 (59-59.2) | 60.2 (59.5-60.5) | 116 (115-116) | 5 (5-5) | 0 (0-0) | 147 (134-172) |
| go-fiber | 3 | 56.7 (56.2-56.8) | 59 (59-59.3) | 59.7 (59.6-59.8) | 116 (115-116) | 5 (5-5) | 0 (0-0) | 181 (158-230) |

## 50-way race (`race.js`)

| build | runs | POST p50 ms | POST p95 ms | POST p99 ms | 303 | 409 | other | errors % | memory max MiB |
|---|---|---|---|---|---|---|---|---|---|
| go | 3 | 74.2 (64.1-75.5) | 79.3 (67.7-81.4) | 80.6 (68-82) | 1 (1-1) | 49 (49-49) | 0 (0-0) | 0 (0-0) | 84.3 (79.8-84.4) |
| go-fiber | 3 | 74.1 (73.9-74.8) | 79.1 (78.8-80.7) | 79.4 (79.1-81.1) | 1 (1-1) | 49 (49-49) | 0 (0-0) | 0 (0-0) | 82.9 (79.2-83.4) |
