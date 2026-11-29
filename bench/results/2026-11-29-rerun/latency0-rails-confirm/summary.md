# Bench summary

Rebuilt from the rows in this directory (`bench.sh --summary`, bench:T4,
bench:V3); runs of 2026-11-29: the dates in the rows and configs.

- machine: Mac16,12, Apple M4, 10 cores, macOS 26.7.2: `machine.md`
- versions: `versions.md`; server settings: `config-<build>.md` (root C8)
- fake Google latency 0 ms (root V13): supplementary, root C17 decides at 50 ms (bench:C7); calendar connected (bench:T6)
- 3 run(s) per scenario per build, one build running at a time (bench:C3)
- p95 budget for peak throughput: 200 ms (bench:C5)
- scenarios: slots booking race
- slot page rates: 50,400,800/s, 30 s each after 15 s uncounted warm-up at 20/s; latency at 50/s
- booking: 5/s for 30 s

Each cell: median (min-max) over the runs. Memory: physical footprint
of the server's process tree (macOS `footprint`, "Summary Footprint" over
every pid in the tree; shared pages counted once), sampled every 1 s;
max = highest sample during the run (bench:T7).

## Slot page (`slots.js`), latency at 50/s

| build | runs | p50 ms | p95 ms | p99 ms | max throughput /s | peak within budget /s | errors % | memory max MiB | peak at top step (lower bound) |
|---|---|---|---|---|---|---|---|---|---|
| rails | 3 | 8.4 (8.4-8.8) | 10.9 (10.9-23.5) | 28.4 (25.6-60.6) | 571 (567-577) | 400 (400-400) | 5.3 (5.2-5.6) | 1765 (1728-1801) | 0 of 3 |

## Slot page steps

Every step of every run; "passed" counts the runs whose step met bench:C5.
errors %: non-200 or degraded pages; degraded: 200s with `#google-notice` (bench B4).
CPU: 100 % = one core (bench:C6).

| build | rate /s | p95 ms | delivered /s | errors % | degraded | passed | k6 CPU % | fake CPU % | server CPU % | all processes CPU % |
|---|---|---|---|---|---|---|---|---|---|---|
| rails | 50 | 10.9 (10.9-23.5) | 50 (50-50) | 0 (0-0) | 0 (0-0) | 3 of 3 | 2 (1.9-2) | 0.6 (0.6-0.6) | 37.8 (37.7-47.5) | 124 (121-132) |
| rails | 400 | 43.5 (40.2-43.7) | 400 (400-400) | 0 (0-0) | 0 (0-0) | 3 of 3 | 14.9 (14.6-15.3) | 5.5 (5.4-5.6) | 357 (349-366) | 456 (449-467) |
| rails | 800 | 1627 (1612-1647) | 571 (567-577) | 9.5 (9.3-9.9) | 1634 (1589-1713) | 0 of 3 | 25.3 (24.5-25.8) | 7.4 (7.1-7.6) | 780 (771-784) | 916 (914-919) |

## Single booking (`booking.js`)

| build | runs | POST p50 ms | POST p95 ms | POST p99 ms | flow p95 ms | bookings /s | errors % | memory max MiB |
|---|---|---|---|---|---|---|---|---|
| rails | 3 | 11.6 (10.6-13.7) | 39.8 (24-48.9) | 107 (41.9-168) | 57.9 (47.8-81.9) | 5 (5-5) | 0 (0-0) | 1876 (1859-1883) |

## 50-way race (`race.js`)

| build | runs | POST p50 ms | POST p95 ms | POST p99 ms | 303 | 409 | other | errors % | memory max MiB |
|---|---|---|---|---|---|---|---|---|---|
| rails | 3 | 55.1 (51-80) | 101 (83.8-101) | 104 (85-105) | 1 (1-1) | 49 (49-49) | 0 (0-0) | 0 (0-0) | 1888 (1884-1891) |
