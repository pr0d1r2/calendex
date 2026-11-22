# Bench summary

Run of 2026-11-22 (bench:T4, bench:V3).

- machine: Mac16,12, Apple M4, 10 cores, macOS 26.7.2: `machine.md`
- versions: `versions.md`; server settings: `config-<build>.md` (root C8)
- fake Google latency 50 ms (root V13); calendar connected (bench:T6)
- 5 run(s) per scenario per build, one build running at a time (bench:C3)
- p95 budget for peak throughput: 200 ms (bench:C5)
- slot page rates: 25,50,100,200,400,800,1600/s, 30 s each after 15 s uncounted warm-up at 20/s; latency at 50/s
- booking: 5/s for 30 s; LiveView: 200 bookers

Each cell: median (min-max) over the runs. Memory: physical footprint
of the server's process tree (macOS `footprint`, "Summary Footprint" over
every pid in the tree; shared pages counted once), sampled every 1 s;
max = highest sample during the run (bench:T7).

## Slot page (`slots.js`)

| build | runs | p50 ms | p95 ms | p99 ms | max throughput /s | peak within budget /s | errors % | memory max MiB |
|---|---|---|---|---|---|---|---|---|
| rails | 5 | 62.5 (62.2-62.6) | 68.5 (67.2-70) | 78.6 (75.1-83.2) | 388 (388-390) | 200 (200-200) | 0 (0-0) | 1860 (1779-1887) |
| phoenix | 5 | 61.4 (59.4-66.1) | 81.7 (64.2-91.8) | 93 (73-94.4) | 1596 (1594-1600) | 800 (800-1600) | 0 (0-0) | 491 (457-502) |
| go | 5 | 55.1 (55.1-55.2) | 56.6 (56.5-56.6) | 57 (56.9-57.2) | 1600 (1600-1600) | 1600 (1600-1600) | 0 (0-0) | 45.9 (45.4-46.9) |

## Single booking (`booking.js`)

| build | runs | POST p50 ms | POST p95 ms | POST p99 ms | flow p95 ms | bookings /s | errors % | memory max MiB |
|---|---|---|---|---|---|---|---|---|
| rails | 5 | 68.6 (66.9-71.7) | 89.7 (85.8-109) | 121 (101-238) | 178 (165-190) | 5 (5-5) | 0 (0-0) | 1980 (1951-1993) |
| phoenix | 5 | 63.8 (63.6-64) | 70.3 (69.6-71.1) | 72.5 (71.4-73.8) | 144 (143-145) | 5 (5-5) | 0 (0-0) | 305 (305-311) |
| go | 5 | 58.5 (58.2-58.7) | 60.6 (60.6-60.7) | 61.4 (61-61.9) | 118 (118-119) | 5 (5-5) | 0 (0-0) | 31.5 (31.2-45.4) |

## 50-way race (`race.js`)

| build | runs | POST p50 ms | POST p95 ms | POST p99 ms | 303 | 409 | other | errors % | memory max MiB |
|---|---|---|---|---|---|---|---|---|---|
| rails | 5 | 131 (128-165) | 195 (186-219) | 200 (189-221) | 1 (1-1) | 49 (49-49) | 0 (0-0) | 0 (0-0) | 2000 (1994-2002) |
| phoenix | 5 | 78.5 (73.7-87.6) | 278 (271-279) | 331 (324-333) | 1 (1-1) | 49 (49-49) | 0 (0-0) | 0 (0-0) | 296 (296-304) |
| go | 5 | 80.4 (73.3-92) | 88.1 (79.5-99.9) | 88.4 (80.2-102) | 1 (1-1) | 49 (49-49) | 0 (0-0) | 0 (0-0) | 32.7 (31.7-32.9) |

## LiveView join (`liveview_join.js`, Phoenix only)

| build | runs | join p50 ms | join p95 ms | join p99 ms | render p95 ms | joined | errors % | memory before MiB | memory max MiB | KiB per booker |
|---|---|---|---|---|---|---|---|---|---|---|
| phoenix | 5 | 156 (155-158) | 268 (267-269) | 314 (308-317) | 280 (264-284) | 200 (200-200) | 0 (0-0) | 319 (295-334) | 375 (373-376) | 280 (211-413) |

## Reading the tables

- **Sustained throughput** = "max throughput /s" on the slot page: the
  highest rate k6 delivered over a 30 s step (Rails saturates at ~388/s
  when 400–1600/s are offered; Phoenix and Go deliver the top step,
  1600/s, so theirs is a lower bound). Booking runs at a fixed 5/s, so
  "bookings /s" only shows every build kept up.
- **Peak within budget** = top offered rate whose step kept p95 ≤ 200 ms,
  errors ≤ 1 %, ≥ 95 % delivered (bench:C5). Phoenix's steps are not
  monotonic: in every run p95 is over budget at 100/s (~268 ms), 200/s
  (~248 ms) and 400/s (~202 ms) and within it at 800/s (105 ms); a tail
  of ~250–300 ms requests at a roughly fixed count per second. The
  per-step numbers are in each `slots-<n>.row.json` (`steps`).
- **Race**: every run of every build gave exactly 1 × 303 and 49 × 409
  (root V2, bench:V2); latencies are the 50 POSTs of one burst.
- **Memory**: Rails' tree is 15 processes (the Puma master, 10 Puma
  workers, Solid Queue's processes); Phoenix and Go are one OS process
  each (plus Phoenix's `epmd`, outside the tree).
- Machine state during the run, and what else ran: `machine.md`.
  Test suites: `tests.md`. Verdict (root C17): `verdict.md`.
