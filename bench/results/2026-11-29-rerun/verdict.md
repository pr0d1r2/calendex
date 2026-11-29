# Verdict: 2026-11-29

**CLEAN** (`contamination.md`). This run rechecks the 2026-11-29
verdict after wave 24 fixed Phoenix's connection churn and made the
slot check count degraded pages (`summary.md`). **No root C17 outcome
changed:** Phoenix, go and go-fiber each still replace Rails at 50 ms.
Phoenix's slot peak doubled, from 800 to 1600/s.

The rule and how it is applied are as in `../2026-11-29/verdict.md`:
per scenario a challenger wins at ≥ 2×, with errors compared at the
peak step (owner, 2026-11-29), and open tooling gaps ≤ Rails'.
Phoenix's figures are 5 runs. Rails, go and go-fiber are 3-run
confirmation runs, except go-fiber's full 0 ms ladder (5 runs).

## At 50 ms (deciding, bench:C7)

| scenario | metric | rails | phoenix | ratio | go | ratio | go-fiber | ratio |
|---|---|---|---|---|---|---|---|---|
| slot page | p95 ms at 50/s | 67.8 | 59.3 | 1.14 | 56.0 | 1.21 | 56.0 | 1.21 |
| slot page | peak /s | 200 | 1600 | 1600 ÷ 200 = **8.0** | 6400 | **32** | 6400 | **32** |
| booking | POST p95 ms | 93.1 | 64.0 | 1.45 | 59.2 | 1.57 | 59.0 | 1.58 |
| race | POST p95 ms | 181.1 | 82.2 | 181.1 ÷ 82.2 = **2.20** | 79.3 | **2.28** | 79.1 | **2.29** |

- **Errors at the peak step:** 0 % for every build, and no degraded
  page (the new body check). Booking and race: 0 % everywhere.
- **Open tooling gaps** (`bench/parity.md`, unchanged): Rails 22,
  Phoenix 17, go 14, go-fiber 15.
- **Result:** every challenger wins 2 of 3 scenarios (slot peak and
  race) → **replace Rails**, for each of Phoenix, go and go-fiber.

### How firm the wins are

- **Slot peak:** 8× for Phoenix, 32× for each Go stack. Far from the
  line.
- **Race:** Phoenix is now close to it. Its worst run (90.6 ms) against
  Rails' best gives 1.98× with today's Rails (179.7 ms), or 1.91× with
  2026-11-29's (172.7 ms). The median ratio (2.20×) clears the bar; a
  worst-against-best reading would not. Go's and go-fiber's worst runs
  stay at or above 2.1×.
- **Booking:** still no win (1.45–1.58×).

## At 0 ms (supplementary)

| | slot p95 at 50/s | slot peak | booking p95 | race p95 | wins |
|---|---|---|---|---|---|
| phoenix | 1.82 | **4.0** | **4.02** | **3.83** | 3 of 3 |
| go | **4.04** | **16** | **8.84** | **3.29** | 3 of 3 |
| go-fiber | **4.04** | **16** | **8.12** | **4.17** | 3 of 3 |

Unchanged from 2026-11-29: every challenger wins 3 of 3.

## What changed and why

- **Phoenix's ceiling moved from ports to CPU.** TIME_WAIT on the
  fake's port fell from about 16,000 to 0 at 800/s and above. At 1600/s
  the BEAM now uses 7.5–7.8 cores of 10, and the machine 9.0–9.2. This
  settles the open question of 2026-11-29: its 1600/s failure was the
  connection churn, not the BEAM.
- **No earlier pass was a degraded page.** No step at or below any
  build's peak served the notice page. The only degraded pages were
  Rails at 0 ms, 800/s, a step that fails anyway.
- **Whole-ladder error reading** (not deciding since 2026-11-29):
  Phoenix's median fell from 34.6 % to 12.4 % at 50 ms. It is still
  above Rails' 1.7 %, so the outcome under that reading is unchanged.
- **Rails got slower at 0 ms** for booking (34 → 39.8 ms) and race
  (81.9 → 100.6 ms). A plausible cause is the notice job now inserted in
  the booking transaction (root V6). Its 50 ms numbers barely moved.

## Caveats

- k6 still shares the machine. The Go stacks and now Phoenix are
  machine-bound at their top steps, so their peaks are this harness's,
  not the servers' own.
- Rails, go and go-fiber ran 3 runs, not 5 (bench C3 asks for 5). They
  confirm the 5-run results of 2026-11-29 at the steps that decide; they
  are not a fresh full bench of those builds.
- A nix garbage collection outside the bench ran during one Phoenix run
  at 25–100/s (`machine.md`); no deciding step was affected.
