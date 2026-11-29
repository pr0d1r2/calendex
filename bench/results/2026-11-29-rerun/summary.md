# Bench, 2026-11-29: summary

**CLEAN** (`contamination.md`): foreign CPU was 0.00 cores in every
window. All runs were on AC. One nix garbage collection outside the
bench touched three low steps of one Phoenix run and no deciding step
(`machine.md`).

## Why this run

Wave 24 changed what the 2026-11-29 run measured:

- Phoenix's calendar client now reuses connections (phoenix calendar
  B2, httpc `max_sessions: 1000`). On 2026-11-29 Phoenix left about
  16,000 sockets in TIME_WAIT on the fake's port from 800/s, so its
  1600/s failure could have been ports or CPU.
- `slots.js` now counts a degraded slot page (`id="google-notice"`,
  free/busy failed) as an error (bench B4).
- Rails caps each calendar call at 2 s in total (rails calendar B2).
- Every booking write enqueues its notice job in its own transaction
  (root V6), moves lock the row (root V9), and the Go builds run with
  `CALENDEX_ENV=production`.

So Phoenix ran in full, and the other builds ran confirmation runs at
their peak step and the next one.

| phase | build | runs | what |
|---|---|---|---|
| `latency50/`, `latency0/` | phoenix | 5 | full ladder 25–6400/s, booking, race, LiveView join |
| `latency50-rails-confirm/`, `latency0-rails-confirm/` | rails | 3 | peak and next step, booking, race |
| `latency50-go-confirm/`, `latency0-go-confirm/` | go, go-fiber | 3 | peak and next step, booking, race |
| `latency0-go-fiber-ladder/`, `latency0-go-fiber-extra/` | go-fiber | 5 | full ladder and 6400–25600/s: 12800/s passed 2 of 3 confirmation runs, so the peak was checked in full |

The contract suite (58 checks) passed on all four builds before any
load, and again before each phase.

## Phoenix slot page, per step

Median p95 ms (runs passed of 5). No step served a degraded page.
TIME_WAIT is the maximum on the fake's port; CPU is server and whole
machine in % of one core (10 cores = 1000 %).

| step /s | 50 ms | TIME_WAIT | CPU server/all | 0 ms | CPU server/all |
|---|---|---|---|---|---|
| 25 | 61.3 (5) | 5 | 13/95 | 7.9 (5) | 13/91 |
| 50 | 59.3 (5) | 0 | 21/110 | 6.0 (5) | 20/98 |
| 100 | 56.8 (5) | 325 | 34/114 | 4.7 (5) | 33/112 |
| 200 | 55.6 (5) | 533 | 55/127 | 3.9 (5) | 53/124 |
| 400 | 55.3 (5) | 325 | 125/194 | 3.9 (5) | 114/181 |
| 800 | 55.6 (5) | 0 | 284/362 | 4.3 (5) | 268/344 |
| 1600 | **99.5 (4)** | 0 | 782/915 | **17.5 (5)** | 776/906 |
| 3200 | 1518 (0), 24.5 % errors | 0 | 768/920 | 1370 (0), 43.5 % errors | 749/921 |
| 6400 | 1712 (0), 31.3 % errors | 0 | 743/900 | 1414 (0), 58.9 % errors | 714/904 |

- **Peak 1600/s at both latencies, up from 800/s.** At 50 ms, run 5
  failed 1600/s on p95 alone (246 ms, 0 errors), so 4 of 5 runs reached
  1600.
- **The ceiling is now CPU:** from 1600/s the BEAM uses 7.5–7.8 cores
  and the machine 9.0–9.2 of 10, while TIME_WAIT on the fake's port is
  0 from 800/s up. The 2026-11-29 ceiling at 800/s was port pressure.

## Confirmation runs (3 runs; 2026-11-29 median in brackets)

| build | latency | peak step | next step | peak |
|---|---|---|---|---|
| rails | 50 ms | 200/s: 75.2 ms, 3/3 (79.9) | 400/s: 422 ms, 0/3 (1026) | 200/s, unchanged |
| rails | 0 ms | 400/s: 43.5 ms, 3/3 (72.3) | 800/s: 1627 ms, 0/3, 4,936 degraded pages | 400/s, unchanged |
| go | 50 ms | 6400/s: 54.0 ms, 3/3 | 12800/s: 229 ms, 0/3 (252) | 6400/s, unchanged |
| go | 0 ms | 6400/s: 1.1 ms, 3/3 | 12800/s: 226 ms, 0/3 (250) | 6400/s, unchanged |
| go-fiber | 50 ms | 6400/s: 53.8 ms, 3/3 | 12800/s: 213 ms, 0/3 (265) | 6400/s, unchanged |
| go-fiber | 0 ms | 6400/s: 5/5 in the full ladder | 12800/s: 1 of 5 in the full extra ladder (207 ms median) | 6400/s, unchanged; 12800/s is its edge |

- Rails at 0 ms, 800/s: under overload some calendar calls hit the new
  2 s cap and Rails serves the notice page; the body check now counts
  them. The step fails either way.
- Both Go stacks delivered more above their peak (11,159–12,241/s at
  12800/s offered, against 9,780–10,622/s before). The machine stays
  the limit at about 9 of 10 cores.

## Booking and race, POST p95 ms (2026-11-29 in brackets)

| | rails | phoenix | go | go-fiber |
|---|---|---|---|---|
| booking, 50 ms | 93.1 (87.7) | 64.0 (64.1) | 59.2 (58.6) | 59.0 (58.7) |
| booking, 0 ms | 39.8 (34) | 9.9 (10.9) | 4.5 (6.1) | 4.9 (6.1) |
| race, 50 ms | 181.1 (181.2) | 82.2 (76.8) | 79.3 (76.6) | 79.1 (78.6) |
| race, 0 ms | 100.6 (81.9) | 26.3 (36) | 30.6 (31.9) | 24.1 (35.5) |

- Every race run of every build: exactly 1 × 303 and 49 × 409 (bench
  V2). Booking and race errors: 0 %.
- LiveView join p95: 58 ms at 50 ms, 7 ms at 0 ms.
- Rails' booking and race p95 rose at 0 ms. The notice job now inserts
  inside the booking transaction (root V6), a plausible cost; 3 runs
  do not confirm it.
