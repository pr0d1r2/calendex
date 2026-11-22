# Verdict

Run of 2026-11-22 on the owner's macOS machine (Mac16,12, Apple M4, 10
cores, 16 GiB, macOS 26.7.2, on AC, Low Power Mode off: `machine.md`);
versions in `versions.md`, server settings in `config-<build>.md`,
numbers in `summary.md`, test suites in `tests.md`, tooling gaps in
`bench/parity.md`.

## The rule

Root C17, fixed by the owner on 2026-11-22 before any number:

> verdict (owner, 2026-11-22, before any number): replace Rails ⇔
> challenger ≥ 2× better on p95 | peak throughput in ≥ 2 of 3 scenarios,
> error rate ⊥ worse, open tooling gaps ≤ Rails'. else keep Rails; mixed
> → no clear answer. effort & defects reported, ⊥ decide.

Applied mechanically:

- per scenario, the challenger **wins** when Rails' median p95 ÷ the
  challenger's median p95 ≥ 2, or the challenger's median peak
  throughput within budget ÷ Rails' ≥ 2 (bench:C5: peak = top offered
  rate with p95 ≤ 200 ms, errors ≤ 1 %, ≥ 95 % delivered);
- only the slot page measures a peak; the booking scenario runs at a
  fixed 5/s and the race is one burst of 50, so those two are decided on
  p95 alone (POST p95);
- error rate not worse: challenger's median errors ≤ Rails' in every
  scenario;
- open tooling gaps: the count in `bench/parity.md` (cells starting with
  `gap`);
- result: ≥ 2 wins and both other conditions → **replace Rails**; 0 wins
  → **keep Rails**; anything in between (1 win, or ≥ 2 wins with errors
  or gaps failing) → **no clear answer** (the rule's "mixed").

## The deciding table

Medians over 5 runs per scenario per build; ratio > 1 = challenger
better.

| scenario | metric | rails | phoenix | phoenix ratio | go | go ratio |
|---|---|---|---|---|---|---|
| slot page | p95 ms (at 50/s) | 68.5 | 81.7 | 0.84 | 56.6 | 1.21 |
| slot page | peak within budget /s | 200 | 800 | **4.0** | 1600 | **8.0** |
| single booking | POST p95 ms (5/s) | 89.7 | 70.3 | 1.28 | 60.6 | 1.48 |
| 50-way race | POST p95 ms | 195 | 278 | 0.70 | 88.1 | **2.21** |
| all | errors % | 0 | 0 | not worse | 0 | not worse |
| all | open tooling gaps | 22 | 17 | ≤ Rails | 14 | ≤ Rails |

| challenger | wins (≥ 2×) | errors | gaps | result |
|---|---|---|---|---|
| phoenix | 1 of 3 (slot page, peak) | not worse | 17 ≤ 22 | **no clear answer** |
| go | 2 of 3 (slot page, peak; race, p95) | not worse | 14 ≤ 22 | **replace Rails** |

Neither result depends on the reading of "mixed" for Go. For Phoenix,
reading a single win as "keep Rails" instead gives "keep Rails"; under
no reading does Phoenix reach "replace Rails".

## How firm each deciding number is

- **Slot page peak, both challengers**: the scenario's top step is
  1600/s; Go held it in 5 of 5 runs (p95 52 ms there) and Phoenix in 1
  of 5, so 1600 is a lower bound for Go and the ratios are at least
  what the table says. Rails saturates at ~388/s (p95 946–1054 ms at
  400/s offered).
- **Phoenix's slot page peak is non-monotonic**: in every run its p95
  is over budget at 100/s (~268 ms), 200/s (~248 ms) and 400/s (~202
  ms) but within it at 800/s (105 ms). A tail of ~250–300 ms requests
  stays at a roughly fixed count per second, so it falls under the 5 %
  line only at high rates. C5 takes the top passing rate, so the peak
  is 800/s. Read as "highest rate below which every step passes",
  Phoenix's peak is 50/s, under Rails' 200/s, and Phoenix wins no
  scenario. The tail's cause was not investigated in this run (Go and
  Rails pay the same 50 ms fake Google call without it).
- **Go's race win** rests on medians: Go's worst run (p95 99.9 ms)
  against Rails' best (186 ms) is 1.86×, under 2. Booking is the other
  near miss: Go is 1.48× there.
- **Phoenix's race p95 is worse than Rails'** (278 vs 195 ms; p50 78 vs
  131 ms): a tail, not a slower median.

## Context (does not decide)

From `bench/effort.md` (one row per worker per wave; Rails includes 3
backprop rows, Phoenix 1, Go 1 follow-up; shared rows excluded):

| build | rows | tool calls | gate refusals | defects after green | wall time |
|---|---|---|---|---|---|
| rails | 11 | 1340 | 14 | 7 | 298 min |
| phoenix | 9 | 909 | 11 | 4 | 191 min |
| go | 10 | 976 | 11 | 0 | 280 min |

Other numbers: memory footprint at the slot page peak run, median of
max: Rails 1860 MiB (10 Puma workers + Solid Queue), Phoenix 491 MiB, Go
46 MiB. LiveView join (Phoenix only): join p95 268 ms, ~280 KiB per
connected booker. Tests: `tests.md` (rails 718 examples, phoenix 741,
go 624; rails the only build with branch and method coverage).

## Fairness caveats

- **k6 on the same machine** as the server, PostgreSQL, Mailpit and the
  fake Google: the load generator competes for the same 10 cores,
  most at the slot page's high steps, where Rails saturated first.
- **4P + 6E cores sized as 10**: Puma workers, BEAM schedulers and
  `GOMAXPROCS` all = 10 (root C8), though 6 cores are efficiency cores.
- **Pool sizes per the C8 rule**: DB pool per process = threads (Rails
  3 per worker, 10 workers), schedulers (Phoenix 10, one pool), or
  `GOMAXPROCS` (Go 10); the rule gives Rails 30 connections across
  processes and the others 10 in one process.
- **Phoenix LiveView second free/busy**: the slot page is a LiveView;
  its connected mount fetches free/busy again. `slots.js` measures the
  first HTTP render only (D32); the socket join is the LiveView row, so
  a real Phoenix booker pays two fake Google calls where Rails and Go
  pay one.
- **`booking.js` runs at a fixed rate** (5/s for 30 s): it measures
  latency, not a peak, so the booking scenario can be won on p95 only.
- **Build order bias (D34)**: Rails was built first and its waves
  corrected the root spec; Phoenix and Go were built from the frozen
  spec, in parallel, and learned from Rails' mistakes. The effort and
  defect numbers favour the later builds for that reason, and the gap
  count leans against Rails: most rows added from `bench/learnings.md`
  are techniques the later builds found.
- **Desktop session**: the owner's desktop stayed up (Safari, WindowServer,
  an aerial wallpaper; load average 4.6–5.3 before the run, 1.7–2.3
  after). It ran through all three builds alike but not at a constant
  level.
- **Memory sampler cost**: `footprint` every 1 s cost ~0.45 s CPU per
  sample on Rails' 15-process tree, more than on the single-process
  Phoenix and Go servers.
- **Fake Google at 50 ms** (root V13) puts a 50 ms floor under every
  slot page and booking POST in all three builds; the p95 ratios are
  ratios of times that include it.

## Addendum, 2026-11-22: booking and race rerun

Added after the text above, which stays as published. Phoenix's
calendar client queued free/busy calls behind busy keep-alive
connections (`phoenix-tail.md`; calendar:V4, B1 in
`phoenix/lib/calendar/SPEC.md`). After the fix, the booking and race
scenarios were rerun for all three builds in one session, 5 runs each,
fake Google at 50 ms, one build at a time (05:20–05:35 CET, load
average 2.6 before, 2.2 after): `rerun-booking-race.md`, raw k6 JSON in
`rerun/<build>/`. Every race run of every build gave 1 × 303 and
49 × 409; errors 0 % everywhere; gaps 22 / 17 / 14 as above.

| scenario | metric | rails | phoenix | phoenix ratio | go | go ratio |
|---|---|---|---|---|---|---|
| slot page | p95 ms (50/s) | 68.5 | 64.1 | 1.07 | 56.6 | 1.21 |
| slot page | peak within budget /s | 200 | 1600 | **8.0** | 1600 | **8.0** |
| single booking | POST p95 ms (rerun) | 92.6 | 70.8 | 1.31 | 60.8 | 1.52 |
| 50-way race | POST p95 ms (rerun) | 216.5 | 93.8 | **2.31** | 90.6 | **2.39** |

Slot page: Rails and Go from `summary.md`, Phoenix from
`phoenix-tail.md`.

| challenger | published, Phoenix slot page rerun | booking & race from the rerun |
|---|---|---|
| phoenix | 1 of 3 → no clear answer | 2 of 3 (slot page, race) → **replace Rails** |
| go | 2 of 3 → replace Rails | 2 of 3 (slot page, race) → **replace Rails** |

The second column is the honest reading: it judges the Phoenix build
whose slot page is in the table, and the three builds ran booking and
race under the same conditions. Both race wins rest on medians: each
challenger's worst run against Rails' best is under 2× (Phoenix 190 ÷
105.9 = 1.79, Go 190 ÷ 102.7 = 1.85), and Rails' race p95 is the least
stable number (190–236 ms in the rerun, 186–219 in the original).
