# Bench summary

SMOKE RUN of 2026-11-22: tiny loads and durations to prove the pipeline
(bench:T4); these numbers measure nothing and are not published.

- machine: Mac16,12, Apple M4, 10 cores, macOS 26.7.2: `machine.md`
- versions: `versions.md`; server settings: `config-<build>.md` (root C8)
- fake Google latency 50 ms (root V13); calendar connected (bench:T6)
- 1 run(s) per scenario per build, one build running at a time (bench:C3)
- p95 budget for peak throughput: 200 ms (bench:C5)
- slot page rates: 5,10/s, 3 s each after 2 s uncounted warm-up at 20/s; latency at 5/s
- booking: 2/s for 3 s; LiveView: 20 bookers

Each cell: median (min-max) over the runs. RSS: summed resident set of
the server's process tree, sampled every 1 s (forked Puma workers
share pages, which RSS counts once per process).

## Slot page (`slots.js`)

| build | runs | p50 ms | p95 ms | p99 ms | max throughput /s | peak within budget /s | errors % | RSS max MiB |
|---|---|---|---|---|---|---|---|---|
| rails | 1 | 70.3 (70.3-70.3) | 117 (117-117) | 133 (133-133) | 10 (10-10) | 10 (10-10) | 0 (0-0) | 1897 (1897-1897) |
| phoenix | 1 | 57.5 (57.5-57.5) | 121 (121-121) | 205 (205-205) | 10 (10-10) | 10 (10-10) | 0 (0-0) | 225 (225-225) |
| go | 1 | 55 (55-55) | 56 (56-56) | 56.2 (56.2-56.2) | 10 (10-10) | 10 (10-10) | 0 (0-0) | 26.1 (26.1-26.1) |

## Single booking (`booking.js`)

| build | runs | POST p50 ms | POST p95 ms | POST p99 ms | flow p95 ms | bookings /s | errors % | RSS max MiB |
|---|---|---|---|---|---|---|---|---|
| rails | 1 | 144 (144-144) | 215 (215-215) | 228 (228-228) | 332 (332-332) | 2.3 (2.3-2.3) | 0 (0-0) | 1833 (1833-1833) |
| phoenix | 1 | 57.2 (57.2-57.2) | 62.8 (62.8-62.8) | 63.6 (63.6-63.6) | 128 (128-128) | 2.3 (2.3-2.3) | 0 (0-0) | 202 (202-202) |
| go | 1 | 55.9 (55.9-55.9) | 56.8 (56.8-56.8) | 57 (57-57) | 113 (113-113) | 2 (2-2) | 0 (0-0) | 26.2 (26.2-26.2) |

## 50-way race (`race.js`)

| build | runs | POST p50 ms | POST p95 ms | POST p99 ms | 303 | 409 | other | errors % | RSS max MiB |
|---|---|---|---|---|---|---|---|---|---|
| rails | 1 | 409 (409-409) | 646 (646-646) | 682 (682-682) | 1 (1-1) | 49 (49-49) | 0 (0-0) | 0 (0-0) | 1267 (1267-1267) |
| phoenix | 1 | 81.1 (81.1-81.1) | 113 (113-113) | 113 (113-113) | 1 (1-1) | 49 (49-49) | 0 (0-0) | 0 (0-0) | 215 (215-215) |
| go | 1 | 65 (65-65) | 66.7 (66.7-66.7) | 66.9 (66.9-66.9) | 1 (1-1) | 49 (49-49) | 0 (0-0) | 0 (0-0) | 32.4 (32.4-32.4) |

## LiveView join (`liveview_join.js`, Phoenix only)

| build | runs | join p50 ms | join p95 ms | join p99 ms | render p95 ms | joined | errors % | RSS before MiB | RSS max MiB | KiB per booker |
|---|---|---|---|---|---|---|---|---|---|---|
| phoenix | 1 | 62 (62-62) | 84.3 (84.3-84.3) | 105 (105-105) | 78.6 (78.6-78.6) | 20 (20-20) | 0 (0-0) | 214 (214-214) | 215 (215-215) | 60 (60-60) |
