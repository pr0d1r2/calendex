# Bench summary

**CLEAN** (`../contamination.md`). This is the bounded extra run for go
and go-fiber at 0 ms (supplementary, bench:C7): 6400, 12800 and
25600/s. 12800/s fails 5 of 5 for both, so 6400/s is each one's true
peak on this machine, where k6, PostgreSQL and the fake share the 10
cores.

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
| go | 5 | 0.4 (0.3-0.5) | 1.4 (1.1-1.9) | 11 (9.4-15.2) | 10623 (10246-11814) | 6400 (6400-6400) | 0 (0-0) | 257 (245-259) | 0 of 5 |
| go-fiber | 5 | 0.5 (0.4-0.5) | 1.4 (1.1-1.6) | 12.3 (10.9-13.9) | 10431 (9567-10982) | 6400 (6400-6400) | 0 (0-0) | 291 (285-294) | 0 of 5 |

## Slot page steps

Every step of every run; "passed" counts the runs whose step met bench:C5.
errors %: non-200 or degraded pages; degraded: 200s with `#google-notice` (bench B4).
CPU: 100 % = one core (bench:C6).

| build | rate /s | p95 ms | delivered /s | errors % | degraded | passed | k6 CPU % | fake CPU % | server CPU % | all processes CPU % |
|---|---|---|---|---|---|---|---|---|---|---|
| go | 6400 | 1.4 (1.1-1.9) | 6400 (6400-6400) | 0 (0-0) | - | 5 of 5 | 89.6 (79.7-97.9) | 22.7 (19.6-25.6) | 200 (180-223) | 425 (386-502) |
| go | 12800 | 250 (220-262) | 10623 (10246-11814) | 0 (0-0) | - | 0 of 5 | 181 (181-182) | 47.8 (43.6-48.3) | 431 (428-444) | 899 (897-905) |
| go | 25600 | 292 (240-310) | 9190 (8774-11168) | 0 (0-0) | - | 0 of 5 | 179 (171-183) | 43.3 (42-44.3) | 410 (391-420) | 880 (873-884) |
| go-fiber | 6400 | 1.4 (1.1-1.6) | 6400 (6398-6400) | 0 (0-0) | - | 5 of 5 | 95.3 (86.5-96.8) | 24.9 (22.1-25.7) | 199 (175-205) | 448 (394-463) |
| go-fiber | 12800 | 254 (242-278) | 10431 (9567-10982) | 0 (0-0) | - | 0 of 5 | 186 (170-188) | 50.5 (44.8-50.9) | 410 (368-412) | 897 (896-904) |
| go-fiber | 25600 | 274 (268-314) | 9442 (8511-9579) | 0 (0-0) | - | 0 of 5 | 183 (171-188) | 47.2 (41.7-47.6) | 398 (358-401) | 884 (882-891) |
