# Bench summary

Rebuilt from the rows in this directory (`bench.sh --summary`, bench:T4,
bench:V3); runs of 2026-11-29: the dates in the rows and configs.

- machine: Mac16,12, Apple M4, 10 cores, macOS 26.7.2: `machine.md`
- versions: `versions.md`; server settings: `config-<build>.md` (root C8)
- fake Google latency 0 ms (root V13): supplementary, root C17 decides at 50 ms (bench:C7); calendar connected (bench:T6)
- 5 run(s) per scenario per build, one build running at a time (bench:C3)
- p95 budget for peak throughput: 200 ms (bench:C5)
- scenarios: slots
- slot page rates: 6400,12800,25600/s, 30 s each after 15 s uncounted warm-up at 20/s; latency at 6400/s

Each cell: median (min-max) over the runs. Memory: physical footprint
of the server's process tree (macOS `footprint`, "Summary Footprint" over
every pid in the tree; shared pages counted once), sampled every 1 s;
max = highest sample during the run (bench:T7).

## Slot page (`slots.js`), latency at 6400/s

| build | runs | p50 ms | p95 ms | p99 ms | max throughput /s | peak within budget /s | errors % | memory max MiB | peak at top step (lower bound) |
|---|---|---|---|---|---|---|---|---|---|
| go-fiber | 5 | 0.3 (0.3-0.3) | 1.1 (1-1.1) | 8.8 (7.2-10.7) | 12039 (11911-12338) | 6400 (6400-12800) | 0 (0-0) | 290 (289-291) | 0 of 5 |

## Slot page steps

Every step of every run; "passed" counts the runs whose step met bench:C5.
errors %: non-200 or degraded pages; degraded: 200s with `#google-notice` (bench B4).
CPU: 100 % = one core (bench:C6).

| build | rate /s | p95 ms | delivered /s | errors % | degraded | passed | k6 CPU % | fake CPU % | server CPU % | all processes CPU % |
|---|---|---|---|---|---|---|---|---|---|---|
| go-fiber | 6400 | 1.1 (1-1.1) | 6400 (6400-6400) | 0 (0-0) | 0 (0-0) | 5 of 5 | 88.3 (86.2-90.8) | 20 (19-20.5) | 166 (155-170) | 377 (357-392) |
| go-fiber | 12800 | 207 (160-213) | 12039 (11911-12338) | 0 (0-0) | 0 (0-0) | 1 of 5 | 209 (206-210) | 46.6 (45.3-46.9) | 414 (413-420) | 905 (904-906) |
| go-fiber | 25600 | 227 (219-236) | 11358 (11197-11691) | 0 (0-0) | 0 (0-0) | 0 of 5 | 203 (201-204) | 45.6 (44.5-46.1) | 405 (404-408) | 893 (892-895) |
