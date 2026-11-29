# Bench summary

**CLEAN** (`../contamination.md`). This is the bounded extra run for go
and go-fiber, which still passed 6400/s in every `../latency50/` run:
6400, 12800 and 25600/s, fake Google at 50 ms. go-fiber's rows are its
AC rerun of 15:44-15:54; the first attempt ran on battery and was set
aside (`../machine.md`). 12800/s fails 5 of 5 for both, so 6400/s is
each one's true peak on this machine. At 12800/s the whole machine
runs ~8.9 of 10 cores (k6 ~1.8 of them).

Rebuilt from the rows in this directory (`bench.sh --summary`, bench:T4,
bench:V3); runs of 2026-11-29: the dates in the rows and configs.

- machine: Mac16,12, Apple M4, 10 cores, macOS 26.7.2: `machine.md`
- versions: `versions.md`; server settings: `config-<build>.md` (root C8)
- fake Google latency 50 ms (root V13); calendar connected (bench:T6)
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
| go | 5 | 51.2 (51.1-51.3) | 55 (52.3-56.2) | 62.5 (57.9-65.6) | 10068 (9628-12004) | 6400 (6400-6400) | 0 (0-0) | 292 (290-311) | 0 of 5 |
| go-fiber | 5 | 51.2 (51.2-51.3) | 57.2 (55.2-58.7) | 67.3 (64.5-69.4) | 9780 (9562-10357) | 6400 (6400-6400) | 0 (0-0) | 331 (325-333) | 0 of 5 |

## Slot page steps

Every step of every run; "passed" counts the runs whose step met bench:C5.
errors %: non-200 or degraded pages; degraded: 200s with `#google-notice` (bench B4).
CPU: 100 % = one core (bench:C6).

| build | rate /s | p95 ms | delivered /s | errors % | degraded | passed | k6 CPU % | fake CPU % | server CPU % | all processes CPU % |
|---|---|---|---|---|---|---|---|---|---|---|
| go | 6400 | 55 (52.3-56.2) | 6400 (6399-6400) | 0 (0-0) | - | 5 of 5 | 93.2 (85.1-98.1) | 25.5 (23.2-26.8) | 244 (213-251) | 467 (414-485) |
| go | 12800 | 252 (196-264) | 10068 (9628-12004) | 0 (0-0) | - | 0 of 5 | 175 (174-176) | 51.5 (48.5-52.2) | 451 (446-469) | 885 (883-891) |
| go | 25600 | 280 (230-293) | 9108 (8815-11502) | 0 (0-0) | - | 0 of 5 | 174 (172-178) | 48.8 (47.5-50.6) | 433 (426-456) | 871 (864-884) |
| go-fiber | 6400 | 57.2 (55.2-58.7) | 6398 (6395-6400) | 0 (0-0) | - | 5 of 5 | 95.8 (89.5-101) | 26.7 (25-28.6) | 231 (208-240) | 488 (457-538) |
| go-fiber | 12800 | 265 (249-271) | 9780 (9562-10357) | 0 (0-0) | - | 0 of 5 | 179 (177-180) | 53.7 (52.8-55.4) | 409 (403-411) | 888 (885-890) |
| go-fiber | 25600 | 287 (277-308) | 8887 (8642-9072) | 0 (0-0) | - | 0 of 5 | 181 (176-182) | 49.4 (49-49.7) | 396 (395-400) | 872 (870-874) |
