# Bench, 2026-11-29: summary

**CLEAN** (`contamination.md`): foreign CPU was 0.00 cores at every
deciding step and at most 0.04 in any window. Every published run ran
on AC (`machine.md`). This is the first clean run of the full bench
with all four builds: rails, phoenix, go (chi) and go-fiber (Fiber v3,
its first full bench). It settles what the CONTAMINATED 2026-11-22
ceiling run could not, and it may decide root C17 (`verdict.md`).

Since 2026-11-22, Go's calendar client reuses its connections (go
calendar V4/B1), and chi's handlers became transport-neutral functions
shared with Fiber. So every Go number here is new.

- 5 runs per scenario per build, one build at a time (bench:C3).
- Slot ladder 25–6400/s (bench:C6). go and go-fiber passed 6400/s, so
  they also ran an extra ladder of 6400, 12800 and 25600/s at both
  latencies.
- 50 ms fake Google decides (bench:C7): `latency50/` and
  `latency50-go-extra/`. 0 ms is supplementary: `latency0/` and
  `latency0-go-extra/`.
- Per step: k6, fake, server and whole-machine CPU (rows), plus foreign
  CPU and fake TIME_WAIT (`<phase>/contamination.tsv`, new:
  `bench/contamination.sh`).
- Machine: Mac16,12, Apple M4, 10 cores (4P + 6E), 16 GiB, macOS
  26.7.2, with k6 on the same machine (`machine.md`). Versions:
  `versions.md`. Server settings: `config-<build>.md`. Epoch times of
  every run and step: `times.tsv`.

## Slot page peaks

Peak = top step with p95 ≤ 200 ms, errors ≤ 1 % and ≥ 95 % delivered
(bench:C5). "true" = the next step up fails in 5 of 5 runs.

| build | 50 ms peak | 0 ms peak | what stops the next step |
|---|---|---|---|
| rails | 200/s, true (400 fails 5 of 5) | 400/s, true (800 fails 5 of 5) | 50 ms: 30 Puma threads; it delivers ~387/s whatever the offer. 0 ms: CPU, server ~7.6 cores. |
| phoenix | 800/s, true (1600 fails 5 of 5) | 800/s median (800–1600; 1600 passes in 1 of 5) | CPU: BEAM ~8.1 cores, machine ~9.2 of 10. At 50 ms the fake's TIME_WAIT also sits at ~15,700 of 16,384 ports (`contamination.md`). |
| go | 6400/s, true (12800 fails 5 of 5) | 6400/s, true (12800 fails 5 of 5) | the machine: ~8.9 of 10 cores (k6 ~1.8, server ~4.5). At 12800 offered it delivers ~10,100/s (50 ms) and ~10,600/s (0 ms). |
| go-fiber | 6400/s, true (12800 fails 5 of 5) | 6400/s, true (12800 fails 5 of 5) | the same: ~9,800/s (50 ms) and ~10,400/s (0 ms) delivered at 12800 offered |

Against the contaminated 2026-11-22 ceiling run: Rails is unchanged,
as `../2026-11-22/ceiling/contamination.md` predicted. Phoenix is the
same at 50 ms. At 0 ms it is 800 instead of 1600, because 1600/s is
its edge (1 of 5 here). Go moved from 1600 to 6400/s at 50 ms now
that port exhaustion is gone, and the machine bounds it at both
latencies.

## Slot page, p95 ms per step (runs passed of 5)

| step /s | rails 50 | phoenix 50 | go 50 | go-fiber 50 | rails 0 | phoenix 0 | go 0 | go-fiber 0 |
|---|---|---|---|---|---|---|---|---|
| 25 | 67.2 (5) | 61.8 (5) | 55.8 (5) | 55.7 (5) | 15.3 (5) | 12.8 (5) | 3.5 (5) | 3.3 (5) |
| 50 | 67.4 (5) | 59.7 (5) | 55.4 (5) | 55.4 (5) | 10.9 (5) | 8.8 (5) | 3.4 (5) | 3.2 (5) |
| 100 | 68.5 (5) | 56.7 (5) | 53.6 (5) | 53.5 (5) | 11.3 (5) | 6.2 (5) | 3 (5) | 2.8 (5) |
| 200 | 79.9 (5) | 56.1 (5) | 53 (5) | 53 (5) | 16.1 (5) | 4.3 (5) | 2.3 (5) | 2.3 (5) |
| 400 | 1026 (0) | 55.8 (5) | 52.8 (5) | 52.9 (5) | 72.3 (5) | 3.8 (5) | 1.6 (5) | 1.5 (5) |
| 800 | 2442 (0) | 57.4 (5) | 52 (5) | 52 (5) | 2468 (0) | 4.5 (5) | 0.7 (5) | 0.7 (5) |
| 1600 | 5434 (0) | 304 (0) | 52 (5) | 52 (5) | 6857 (0) | 800 (1) | 0.5 (5) | 0.5 (5) |
| 3200 | 8762 (0) | 1630 (0) | 51.6 (5) | 51.6 (5) | 10000 (0) | 1873 (0) | 0.5 (5) | 0.4 (5) |
| 6400 | 10000 (0) | 1959 (0) | 52.2 (5) | 52.1 (5) | 10001 (0) | 2242 (0) | 1.1 (5) | 1 (5) |
| 12800 (extra) | - | - | 252 (0) | 265 (0) | - | - | 250 (0) | 254 (0) |
| 25600 (extra) | - | - | 280 (0) | 287 (0) | - | - | 292 (0) | 274 (0) |

Cells are medians over 5 runs. Min–max and every CPU column are in the
phase summaries.

## Booking, race, LiveView (medians; min–max in the phase summaries)

| scenario | metric | rails 50 | phoenix 50 | go 50 | go-fiber 50 | rails 0 | phoenix 0 | go 0 | go-fiber 0 |
|---|---|---|---|---|---|---|---|---|---|
| booking (5/s) | POST p95 ms | 87.7 | 64.1 | 58.6 | 58.7 | 34 | 10.9 | 6.1 | 6.1 |
| race (50 VUs) | POST p95 ms | 181 | 76.8 | 76.6 | 78.6 | 81.9 | 36 | 31.9 | 35.5 |
| race | 1 × 303 & 49 × 409 | 5 of 5 | 5 of 5 | 5 of 5 | 5 of 5 | 5 of 5 | 5 of 5 | 5 of 5 | 5 of 5 |
| LiveView join | p95 ms | - | 59 | - | - | - | 8 | - | - |
| booking & race | errors % | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |

go-fiber's first race passes: exactly 1 × 303 and 49 × 409 in all 10
runs at both latencies (root V2). Phoenix's LiveView join p95 at 50 ms
is 59 ms, down from 268 ms on 2026-11-22, after its calendar client fix
(phoenix calendar V4).

## Memory (footprint of the server's process tree, median of run max, MiB)

| scenario | rails 50 | phoenix 50 | go 50 | go-fiber 50 | rails 0 | phoenix 0 | go 0 | go-fiber 0 |
|---|---|---|---|---|---|---|---|---|
| slot ladder to 6400/s | 1924 | 1241 | 88.6 | 98.7 | 1885 | 1270 | 55.5 | 75.5 |
| booking | 1991 | 487 | 65.6 | 16.2 † | 1984 | 446 | 38.7 | 37.3 |
| race | 2028 | 474 | 52.6 | 24.7 † | 2007 | 403 | 41 | 36.1 |

All of a build's runs share one server process, so each row includes
whatever the earlier scenarios left behind. † go-fiber's 50 ms booking
and race ran on a freshly started server (`machine.md`, harness bug),
so they do not compare with go's.

Phoenix's 1.2 GiB on the slot ladder is overload above its peak:
requests queue for the 10-connection DB pool. The 2026-11-22 ladder
stopped at 1600/s and showed 491 MiB. LiveView KiB per booker cannot be
read from this run (median 7–10 KiB, range 0–44): the BEAM was already
at ~470 MiB from the slot runs and grew little.

## Fake Google TIME_WAIT

This is a new per-step measure (`contamination.md`):

- Rails holds ~11,000 sockets in TIME_WAIT from 400/s, because it
  opens one connection per free/busy call.
- Phoenix at 50 ms holds ~15,000–16,100 from 800/s, against a
  16,384-port range. At 0 ms it holds almost none up to 800/s.
- Go and go-fiber hold none through 6400/s at both latencies.

## Verdict

`verdict.md` gives root C17 for each challenger at 50 ms under both
readings of the error condition, and go vs go-fiber head to head.
