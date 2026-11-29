# Bench summary

Rebuilt from the rows in this directory (`bench.sh --summary`, bench:T4,
bench:V3); runs of 2026-11-29: the dates in the rows and configs.

- machine: Mac16,12, Apple M4, 10 cores, macOS 26.7.2: `machine.md`
- versions: `versions.md`; server settings: `config-<build>.md` (root C8)
- fake Google latency 0 ms (root V13): supplementary, root C17 decides at 50 ms (bench:C7); calendar connected (bench:T6)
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
| go | 3 | 1.3 (1.3-1.3) | 2.7 (2.7-2.8) | 3.1 (3-3.2) | 11646 (11306-11652) | 6400 (6400-6400) | 0 (0-0) | 191 (188-195) | 0 of 3 |
| go-fiber | 3 | 1.2 (1.2-1.2) | 2.6 (2.6-2.7) | 3.1 (3-3.1) | 12241 (12142-12464) | 12800 (6400-12800) | 0 (0-0) | 195 (150-195) | 2 of 3 |

## Slot page steps

Every step of every run; "passed" counts the runs whose step met bench:C5.
errors %: non-200 or degraded pages; degraded: 200s with `#google-notice` (bench B4).
CPU: 100 % = one core (bench:C6).

| build | rate /s | p95 ms | delivered /s | errors % | degraded | passed | k6 CPU % | fake CPU % | server CPU % | all processes CPU % |
|---|---|---|---|---|---|---|---|---|---|---|
| go | 50 | 2.7 (2.7-2.8) | 50 (50-50) | 0 (0-0) | 0 (0-0) | 3 of 3 | 3.3 (3.2-3.3) | 0.7 (0.7-0.7) | 5.9 (5.9-6.4) | 89.7 (89.6-91.9) |
| go | 6400 | 1.2 (1.1-1.2) | 6400 (6400-6400) | 0 (0-0) | 0 (0-0) | 3 of 3 | 91.3 (91.1-92.9) | 20.3 (20.2-20.8) | 183 (182-187) | 397 (397-420) |
| go | 12800 | 226 (224-230) | 11646 (11306-11652) | 0 (0-0) | 0 (0-0) | 0 of 3 | 201 (195-201) | 43.6 (41.8-44) | 431 (414-433) | 885 (867-904) |
| go-fiber | 50 | 2.6 (2.6-2.7) | 50 (50-50) | 0 (0-0) | 0 (0-0) | 3 of 3 | 3.1 (3.1-3.8) | 0.6 (0.6-0.6) | 5.4 (5.3-5.6) | 87.8 (87-104) |
| go-fiber | 6400 | 1 (1-1) | 6400 (6400-6400) | 0 (0-0) | 0 (0-0) | 3 of 3 | 86.1 (85.8-87.6) | 19.1 (19-19.2) | 157 (155-159) | 362 (359-369) |
| go-fiber | 12800 | 173 (115-186) | 12241 (12142-12464) | 0 (0-0) | 0 (0-0) | 2 of 3 | 207 (205-211) | 45.3 (45.2-45.8) | 415 (411-423) | 904 (902-905) |

## Single booking (`booking.js`)

| build | runs | POST p50 ms | POST p95 ms | POST p99 ms | flow p95 ms | bookings /s | errors % | memory max MiB |
|---|---|---|---|---|---|---|---|---|
| go | 3 | 3.2 (3.1-3.2) | 4.5 (4.2-5.1) | 5 (4.6-8.2) | 7.8 (7.4-8.8) | 5 (5-5) | 0 (0-0) | 91.5 (75-191) |
| go-fiber | 3 | 3.3 (3.2-3.4) | 4.9 (4.9-5) | 5.5 (5.3-6.9) | 8.3 (8.2-8.9) | 5 (5-5) | 0 (0-0) | 137 (65.4-180) |

## 50-way race (`race.js`)

| build | runs | POST p50 ms | POST p95 ms | POST p99 ms | 303 | 409 | other | errors % | memory max MiB |
|---|---|---|---|---|---|---|---|---|---|
| go | 3 | 25.6 (12.9-26.6) | 30.6 (17.5-31.8) | 31 (17.8-32.2) | 1 (1-1) | 49 (49-49) | 0 (0-0) | 0 (0-0) | 70.8 (69.2-70.9) |
| go-fiber | 3 | 19.4 (15.3-19.9) | 24.1 (19.5-25.9) | 24.7 (19.8-26.1) | 1 (1-1) | 49 (49-49) | 0 (0-0) | 0 (0-0) | 61.3 (59.4-61.3) |
