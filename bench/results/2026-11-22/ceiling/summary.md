# Ceiling rerun, 2026-11-22: summary

**CONTAMINATED** (`machine.md`): other sessions compiled on the machine
during part of this rerun. These numbers show where each build's
ceiling lies. They do not decide root C17. `contamination.md` measures
the foreign load per run and step, and finds that it moves no peak.

Slot ladder 25–1600/s plus 3200 and 6400/s (bench:C6), with 5 runs per
build. 50 ms fake Google decides; 0 ms is supplementary (bench:C7). The
phase summaries hold every step: `latency50/summary.md`,
`latency0/summary.md` and `latency0-go-extra/summary.md`. Fake and k6
headroom are in `fake-headroom/README.md`: the fake limits no step.

## Slot page, p95 ms per step (runs passed of 5)

| step /s | rails 50 | phoenix 50 | go 50 | rails 0 | phoenix 0 | go 0 |
|---|---|---|---|---|---|---|
| 25 | 68.8 (5) | 60.6 (5) | 55.9 (5) | 13.3 (5) | 8.6 (5) | 2.8 (5) |
| 50 | 68.5 (5) | 59 (5) | 55.5 (5) | 10.7 (5) | 6.7 (5) | 2.4 (5) |
| 100 | 74.6 (5) | 57.6 (5) | 53.6 (5) | 11 (5) | 5.3 (5) | 2 (5) |
| 200 | 89.2 (5) | 56.7 (5) | 53 (5) | 14.9 (5) | 4 (5) | 1.7 (5) |
| 400 | 1230 (0) | 56.8 (5) | 52.8 (5) | 43.5 (5) | 4 (5) | 1 (5) |
| 800 | 2853 (0) | 60.3 (5) | 52 (5) | 1679 (0) | 4.3 (5) | 0.7 (5) |
| 1600 | 5883 (0) | 1537 (0) | 52.3 (5) | 7327 (0) | 10.7 (5) | 0.5 (5) |
| 3200 | 9390 (0) | 2140 (0) | 4066 (0) | 7770 (0) | 1326 (0) | 0.5 (5) |
| 6400 | 10000 (0) | 2080 (0) | 2117 (0) | 9010 (0) | 1572 (0) | 1 (5) |
| 12800 | - | - | - | - | - | 1831 (0) |

## Peaks and what stops them

| build | 50 ms peak | 0 ms peak | limit at next step |
|---|---|---|---|
| rails | 200/s | 400/s | 50 ms: 30 Puma threads ÷ ~80 ms ≈ 375/s; 0 ms: CPU |
| phoenix | 800/s | 1600/s | CPU: ~8 cores of BEAM, machine near 10 |
| go | 1600/s | 6400/s | not CPU (≤ 2 cores): ephemeral ports, default transport keeps 2 idle connections per host |

## 0 ms, booking and race

| | rails | phoenix | go |
|---|---|---|---|
| booking POST p95 | 46.9 ms | 10.0 ms | 4.2 ms |
| race POST p95 | 86.7 ms | 22.7 ms | 26.5 ms |
| race correct (1 × 303, 49 × 409) | 5 of 5 | 5 of 5 | 5 of 5 |

C17 ratios computed from these numbers are in `../verdict.md`
(Addendum: ceiling rerun). They are marked as not deciding.
