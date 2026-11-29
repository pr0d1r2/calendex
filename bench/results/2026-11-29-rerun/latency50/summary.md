# Bench summary

Rebuilt from the rows in this directory (`bench.sh --summary`, bench:T4,
bench:V3); runs of 2026-11-29: the dates in the rows and configs.

- machine: Mac16,12, Apple M4, 10 cores, macOS 26.7.2: `machine.md`
- versions: `versions.md`; server settings: `config-<build>.md` (root C8)
- fake Google latency 50 ms (root V13); calendar connected (bench:T6)
- 5 run(s) per scenario per build, one build running at a time (bench:C3)
- p95 budget for peak throughput: 200 ms (bench:C5)
- scenarios: slots booking race liveview_join
- slot page rates: 25,50,100,200,400,800,1600,3200,6400/s, 30 s each after 15 s uncounted warm-up at 20/s; latency at 50/s
- booking: 5/s for 30 s
- LiveView: 200 bookers

Each cell: median (min-max) over the runs. Memory: physical footprint
of the server's process tree (macOS `footprint`, "Summary Footprint" over
every pid in the tree; shared pages counted once), sampled every 1 s;
max = highest sample during the run (bench:T7).

## Slot page (`slots.js`), latency at 50/s

| build | runs | p50 ms | p95 ms | p99 ms | max throughput /s | peak within budget /s | errors % | memory max MiB | peak at top step (lower bound) |
|---|---|---|---|---|---|---|---|---|---|
| phoenix | 5 | 57.3 (57.2-57.4) | 59.3 (59.3-59.6) | 60.2 (59.9-60.3) | 1901 (1841-2120) | 1600 (800-1600) | 12.4 (10.5-18) | 1485 (1408-1786) | 0 of 5 |

## Slot page steps

Every step of every run; "passed" counts the runs whose step met bench:C5.
errors %: non-200 or degraded pages; degraded: 200s with `#google-notice` (bench B4).
CPU: 100 % = one core (bench:C6).

| build | rate /s | p95 ms | delivered /s | errors % | degraded | passed | k6 CPU % | fake CPU % | server CPU % | all processes CPU % |
|---|---|---|---|---|---|---|---|---|---|---|
| phoenix | 25 | 61.3 (61.2-61.9) | 25 (25-25) | 0 (0-0) | 0 (0-0) | 5 of 5 | 1.3 (1.2-1.4) | 0.4 (0.3-0.4) | 13 (12.6-14) | 95.4 (95.1-313) |
| phoenix | 50 | 59.3 (59.3-59.6) | 50 (50-50) | 0 (0-0) | 0 (0-0) | 5 of 5 | 1.9 (1.7-2.7) | 0.5 (0.5-0.6) | 21.2 (20.7-23.2) | 110 (98.4-379) |
| phoenix | 100 | 56.8 (56.2-57) | 100 (100-100) | 0 (0-0) | 0 (0-0) | 5 of 5 | 3.4 (2.5-3.5) | 0.9 (0.7-0.9) | 33.9 (33.5-35) | 114 (112-174) |
| phoenix | 200 | 55.6 (55.4-55.8) | 200 (200-200) | 0 (0-0) | 0 (0-0) | 5 of 5 | 4.3 (4-4.3) | 1.5 (1.2-1.6) | 55 (53.9-56.7) | 127 (125-201) |
| phoenix | 400 | 55.3 (55.3-55.3) | 400 (400-400) | 0 (0-0) | 0 (0-0) | 5 of 5 | 7.5 (7.1-7.6) | 2.2 (2-2.3) | 125 (123-128) | 194 (193-271) |
| phoenix | 800 | 55.6 (55.5-56) | 800 (800-800) | 0 (0-0) | 0 (0-0) | 5 of 5 | 15.4 (15-16.4) | 4.6 (4.6-5) | 284 (277-308) | 362 (355-439) |
| phoenix | 1600 | 99.5 (89.2-246) | 1600 (1597-1600) | 0 (0-0) | 0 (0-0) | 4 of 5 | 35 (34.3-35.1) | 9.4 (9-9.7) | 783 (776-789) | 915 (889-925) |
| phoenix | 3200 | 1518 (1459-1605) | 1901 (1647-2024) | 24.5 (7.5-31.9) | 0 (0-0) | 0 of 5 | 49.1 (42.3-53.7) | 9.2 (8.6-9.4) | 769 (763-773) | 920 (917-922) |
| phoenix | 6400 | 1712 (1567-1859) | 1841 (1449-2120) | 31.3 (8.5-36.6) | 0 (0-0) | 0 of 5 | 52.6 (48.7-60.6) | 9.4 (8.8-9.5) | 743 (728-754) | 900 (891-908) |

## Single booking (`booking.js`)

| build | runs | POST p50 ms | POST p95 ms | POST p99 ms | flow p95 ms | bookings /s | errors % | memory max MiB |
|---|---|---|---|---|---|---|---|---|
| phoenix | 5 | 60.1 (59.5-60.5) | 64 (62.8-64.7) | 64.8 (64.1-66.9) | 130 (128-133) | 5 (5-5) | 0 (0-0) | 617 (486-634) |

## 50-way race (`race.js`)

| build | runs | POST p50 ms | POST p95 ms | POST p99 ms | 303 | 409 | other | errors % | memory max MiB |
|---|---|---|---|---|---|---|---|---|---|
| phoenix | 5 | 76.9 (71.2-85) | 82.2 (74.8-90.6) | 82.5 (75.2-91.5) | 1 (1-1) | 49 (49-49) | 0 (0-0) | 0 (0-0) | 467 (461-483) |

## LiveView join (`liveview_join.js`, Phoenix only)

| build | runs | join p50 ms | join p95 ms | join p99 ms | render p95 ms | joined | errors % | memory before MiB | memory max MiB | KiB per booker |
|---|---|---|---|---|---|---|---|---|---|---|
| phoenix | 5 | 56 (56-57) | 58 (58-59) | 59 (59-60) | 58.3 (57.9-58.6) | 200 (200-200) | 0 (0-0) | 462 (458-462) | 466 (463-468) | 22.6 (17.2-35.8) |
