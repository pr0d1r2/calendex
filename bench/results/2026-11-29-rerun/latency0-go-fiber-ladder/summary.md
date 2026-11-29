# Bench summary

Rebuilt from the rows in this directory (`bench.sh --summary`, bench:T4,
bench:V3); runs of 2026-11-29: the dates in the rows and configs.

- machine: Mac16,12, Apple M4, 10 cores, macOS 26.7.2: `machine.md`
- versions: `versions.md`; server settings: `config-<build>.md` (root C8)
- fake Google latency 0 ms (root V13): supplementary, root C17 decides at 50 ms (bench:C7); calendar connected (bench:T6)
- 5 run(s) per scenario per build, one build running at a time (bench:C3)
- p95 budget for peak throughput: 200 ms (bench:C5)
- scenarios: slots
- slot page rates: 25,50,100,200,400,800,1600,3200,6400/s, 30 s each after 15 s uncounted warm-up at 20/s; latency at 50/s

Each cell: median (min-max) over the runs. Memory: physical footprint
of the server's process tree (macOS `footprint`, "Summary Footprint" over
every pid in the tree; shared pages counted once), sampled every 1 s;
max = highest sample during the run (bench:T7).

## Slot page (`slots.js`), latency at 50/s

| build | runs | p50 ms | p95 ms | p99 ms | max throughput /s | peak within budget /s | errors % | memory max MiB | peak at top step (lower bound) |
|---|---|---|---|---|---|---|---|---|---|
| go-fiber | 5 | 1.3 (1.2-1.5) | 2.7 (2.7-2.8) | 3 (3-3.1) | 6400 (6400-6400) | 6400 (6400-6400) | 0 (0-0) | 77.1 (76.3-77.2) | 5 of 5 |

## Slot page steps

Every step of every run; "passed" counts the runs whose step met bench:C5.
errors %: non-200 or degraded pages; degraded: 200s with `#google-notice` (bench B4).
CPU: 100 % = one core (bench:C6).

| build | rate /s | p95 ms | delivered /s | errors % | degraded | passed | k6 CPU % | fake CPU % | server CPU % | all processes CPU % |
|---|---|---|---|---|---|---|---|---|---|---|
| go-fiber | 25 | 2.8 (2.7-3) | 25 (25-25) | 0 (0-0) | 0 (0-0) | 5 of 5 | 1.9 (1.7-2.6) | 0.4 (0.3-0.4) | 3.3 (3-3.4) | 83.1 (76.3-85.6) |
| go-fiber | 50 | 2.7 (2.7-2.8) | 50 (50-50) | 0 (0-0) | 0 (0-0) | 5 of 5 | 3.5 (3.1-4.2) | 0.7 (0.6-0.7) | 5.9 (5.6-6.1) | 91.2 (88.7-96) |
| go-fiber | 100 | 2.1 (2.1-2.2) | 100 (100-100) | 0 (0-0) | 0 (0-0) | 5 of 5 | 4.5 (4.2-5.5) | 1 (0.9-1) | 8.8 (8.4-8.9) | 93.8 (91.7-108) |
| go-fiber | 200 | 1.8 (1.7-1.8) | 200 (200-200) | 0 (0-0) | 0 (0-0) | 5 of 5 | 7.7 (7.2-7.8) | 1.6 (1.5-1.6) | 14 (13.5-14.1) | 108 (104-123) |
| go-fiber | 400 | 1 (0.9-1) | 400 (400-400) | 0 (0-0) | 0 (0-0) | 5 of 5 | 11 (10.2-11.2) | 2 (1.9-2) | 20.4 (20-20.6) | 120 (112-152) |
| go-fiber | 800 | 0.7 (0.7-0.7) | 800 (800-800) | 0 (0-0) | 0 (0-0) | 5 of 5 | 16 (15.9-16.2) | 2.8 (2.8-2.9) | 27.6 (27.4-28.4) | 124 (122-135) |
| go-fiber | 1600 | 0.5 (0.5-0.5) | 1600 (1600-1600) | 0 (0-0) | 0 (0-0) | 5 of 5 | 21 (20.8-21) | 4.8 (4.8-4.8) | 43.7 (43.7-43.8) | 128 (127-142) |
| go-fiber | 3200 | 0.4 (0.4-0.5) | 3200 (3200-3200) | 0 (0-0) | 0 (0-0) | 5 of 5 | 37.5 (36.9-39.4) | 8 (8-8.1) | 74 (73.6-75.5) | 197 (197-272) |
| go-fiber | 6400 | 1 (0.9-1) | 6400 (6400-6400) | 0 (0-0) | 0 (0-0) | 5 of 5 | 86.7 (85.3-87.7) | 19.2 (19-19.5) | 158 (157-160) | 364 (360-368) |
