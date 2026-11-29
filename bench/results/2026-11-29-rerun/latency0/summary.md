# Bench summary

Rebuilt from the rows in this directory (`bench.sh --summary`, bench:T4,
bench:V3); runs of 2026-11-29: the dates in the rows and configs.

- machine: Mac16,12, Apple M4, 10 cores, macOS 26.7.2: `machine.md`
- versions: `versions.md`; server settings: `config-<build>.md` (root C8)
- fake Google latency 0 ms (root V13): supplementary, root C17 decides at 50 ms (bench:C7); calendar connected (bench:T6)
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
| phoenix | 5 | 4.4 (4-4.4) | 6 (5.9-6.1) | 6.6 (6.4-7) | 2813 (2713-2891) | 1600 (1600-1600) | 32 (31-34.3) | 1267 (1179-1513) | 0 of 5 |

## Slot page steps

Every step of every run; "passed" counts the runs whose step met bench:C5.
errors %: non-200 or degraded pages; degraded: 200s with `#google-notice` (bench B4).
CPU: 100 % = one core (bench:C6).

| build | rate /s | p95 ms | delivered /s | errors % | degraded | passed | k6 CPU % | fake CPU % | server CPU % | all processes CPU % |
|---|---|---|---|---|---|---|---|---|---|---|
| phoenix | 25 | 7.9 (7.8-10.6) | 25 (25-25) | 0 (0-0) | 0 (0-0) | 5 of 5 | 1.2 (1.1-1.3) | 0.2 (0.2-0.2) | 12.5 (12.2-13.1) | 90.9 (89.8-110) |
| phoenix | 50 | 6 (5.9-6.1) | 50 (50-50) | 0 (0-0) | 0 (0-0) | 5 of 5 | 1.7 (1.7-2.3) | 0.3 (0.3-0.3) | 20.2 (19.1-20.4) | 97.8 (-11.6-98.5) |
| phoenix | 100 | 4.7 (4.6-4.9) | 100 (100-100) | 0 (0-0) | 0 (0-0) | 5 of 5 | 3.4 (2.5-3.5) | 0.5 (0.5-0.5) | 32.8 (32.3-34) | 112 (109-128) |
| phoenix | 200 | 3.9 (3.9-4) | 200 (200-200) | 0 (0-0) | 0 (0-0) | 5 of 5 | 4.8 (4.8-5) | 0.7 (0.7-0.7) | 53 (52.6-54) | 124 (122-126) |
| phoenix | 400 | 3.9 (3.9-4) | 400 (400-400) | 0 (0-0) | 0 (0-0) | 5 of 5 | 7.3 (7.3-8) | 1.4 (1.3-1.4) | 114 (112-114) | 181 (180-183) |
| phoenix | 800 | 4.3 (4.1-4.4) | 800 (800-800) | 0 (0-0) | 0 (0-0) | 5 of 5 | 13.7 (13.4-14.2) | 3.4 (3.3-3.4) | 268 (264-270) | 344 (336-349) |
| phoenix | 1600 | 17.5 (15.2-19.7) | 1600 (1600-1600) | 0 (0-0) | 0 (0-0) | 5 of 5 | 34.8 (34.4-35.2) | 8.1 (8.1-8.1) | 776 (767-779) | 907 (898-907) |
| phoenix | 3200 | 1370 (1322-1377) | 2373 (2282-2419) | 43.5 (40.1-44.7) | 0 (0-0) | 0 of 5 | 60.3 (57.5-62.7) | 8.2 (8-8.4) | 749 (734-755) | 921 (921-925) |
| phoenix | 6400 | 1414 (1383-1472) | 2813 (2713-2891) | 58.9 (56.3-64.9) | 0 (0-0) | 0 of 5 | 80.1 (74.2-83.1) | 9 (8.9-9.4) | 714 (672-723) | 905 (872-908) |

## Single booking (`booking.js`)

| build | runs | POST p50 ms | POST p95 ms | POST p99 ms | flow p95 ms | bookings /s | errors % | memory max MiB |
|---|---|---|---|---|---|---|---|---|
| phoenix | 5 | 7 (6.5-7.3) | 9.9 (9.3-10.2) | 10.5 (10.1-11) | 25.4 (24.7-27.9) | 5 (5-5) | 0 (0-0) | 538 (446-541) |

## 50-way race (`race.js`)

| build | runs | POST p50 ms | POST p95 ms | POST p99 ms | 303 | 409 | other | errors % | memory max MiB |
|---|---|---|---|---|---|---|---|---|---|
| phoenix | 5 | 24.1 (15.4-26.7) | 26.3 (17.6-30.1) | 26.7 (18-30.6) | 1 (1-1) | 49 (49-49) | 0 (0-0) | 0 (0-0) | 425 (424-445) |

## LiveView join (`liveview_join.js`, Phoenix only)

| build | runs | join p50 ms | join p95 ms | join p99 ms | render p95 ms | joined | errors % | memory before MiB | memory max MiB | KiB per booker |
|---|---|---|---|---|---|---|---|---|---|---|
| phoenix | 5 | 5 (5-5) | 7 (6-7) | 7 (7-7) | 6.8 (6.8-6.9) | 200 (200-200) | 0 (0-0) | 414 (408-424) | 414 (412-427) | 19.4 (2.3-25.2) |
