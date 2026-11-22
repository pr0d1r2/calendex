# Bench summary

Run of 2026-11-22 (bench:T4, bench:V3).

- machine: Mac16,12, Apple M4, 10 cores, macOS 26.7.2: `machine.md`
- versions: `versions.md`; server settings: `config-<build>.md` (root C8)
- fake Google latency 50 ms (root V13); calendar connected (bench:T6)
- 5 run(s) per scenario per build, one build running at a time (bench:C3)
- p95 budget for peak throughput: 200 ms (bench:C5)
- scenarios: booking race
- booking: 5/s for 30 s

Each cell: median (min-max) over the runs. Memory: physical footprint
of the server's process tree (macOS `footprint`, "Summary Footprint" over
every pid in the tree; shared pages counted once), sampled every 1 s;
max = highest sample during the run (bench:T7).

## Single booking (`booking.js`)

| build | runs | POST p50 ms | POST p95 ms | POST p99 ms | flow p95 ms | bookings /s | errors % | memory max MiB |
|---|---|---|---|---|---|---|---|---|
| rails | 5 | 67.8 (67.5-76.7) | 92.6 (82.7-125) | 111 (102-152) | 192 (178-233) | 5 (5-5) | 0 (0-0) | 1663 (1570-1799) |
| phoenix | 5 | 65.3 (63.2-65.9) | 70.8 (69.9-71.3) | 72 (71.2-72.6) | 146 (144-147) | 5 (5-5) | 0 (0-0) | 192 (190-198) |
| go | 5 | 58.8 (58.2-59.6) | 60.8 (60.5-61.2) | 61.4 (61.1-63.4) | 118 (118-119) | 5 (5-5) | 0 (0-0) | 15.7 (15.1-16.4) |

## 50-way race (`race.js`)

| build | runs | POST p50 ms | POST p95 ms | POST p99 ms | 303 | 409 | other | errors % | memory max MiB |
|---|---|---|---|---|---|---|---|---|---|
| rails | 5 | 136 (121-164) | 217 (190-236) | 229 (191-266) | 1 (1-1) | 49 (49-49) | 0 (0-0) | 0 (0-0) | 1839 (1809-1852) |
| phoenix | 5 | 87.4 (79.1-100) | 93.8 (85.1-106) | 94.3 (86-107) | 1 (1-1) | 49 (49-49) | 0 (0-0) | 0 (0-0) | 200 (199-200) |
| go | 5 | 81.5 (79.9-93.9) | 90.6 (87.7-103) | 91.7 (88.5-103) | 1 (1-1) | 49 (49-49) | 0 (0-0) | 0 (0-0) | 22.5 (21.3-23.3) |
