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

## Addendum, 2026-11-22: ceiling rerun (CONTAMINATED, does not decide)

Added after the text above, which stays as published. On the owner's
request the slot page ladder was raised to 6400/s (bench:C6) and the
scenarios were also run with the fake Google at 0 ms (bench:C7):
`ceiling/` (per-phase `summary.md`, `machine.md`, `versions.md`,
k6 JSON). **That rerun is CONTAMINATED**: other sessions compiled on the
machine during it (nix-daemon rustc builds at `-j 10`, clang, git, load
average up to 32; `ceiling/machine.md`). Its numbers show where each
build tops out. **They must not decide root C17**, and the recomputation
below is shown for that reason only. The verdict stands as the
addendum above left it.

The rule and its mechanical reading are as in "The rule". Open tooling
gaps are unchanged: Rails 22, Phoenix 17, Go 14.

### At 50 ms (root V13, the condition C17 is defined on)

Slot page from `ceiling/latency50/`. Booking and race are the
same-session rerun (`rerun-booking-race.md`); the 50 ms ceiling phase
ran no booking or race.

| scenario | metric | rails | phoenix | phoenix ratio | go | go ratio |
|---|---|---|---|---|---|---|
| slot page | p95 ms (50/s) | 68.5 | 59 | 68.5 ÷ 59 = 1.16 | 55.5 | 68.5 ÷ 55.5 = 1.23 |
| slot page | peak within budget /s | 200 | 800 | 800 ÷ 200 = **4.0** | 1600 | 1600 ÷ 200 = **8.0** |
| single booking | POST p95 ms (rerun) | 92.6 | 70.8 | 92.6 ÷ 70.8 = 1.31 | 60.8 | 92.6 ÷ 60.8 = 1.52 |
| 50-way race | POST p95 ms (rerun) | 216.5 | 93.8 | 216.5 ÷ 93.8 = **2.31** | 90.6 | 216.5 ÷ 90.6 = **2.39** |

Wins: Phoenix 2 of 3 (slot page by peak, race), Go 2 of 3 (slot page by
peak, race). Gaps 17 ≤ 22 and 14 ≤ 22.

Errors: booking and race 0 % for every build. The slot page's generated
"errors %" is over the whole ladder: Rails 2.6, Phoenix 46.2, Go 27.4
(medians). Those are requests shed at offered rates above each build's
peak (Phoenix's DB pool drops them, Go's machine runs out of ephemeral
ports), and the bigger the ladder, the bigger the number. At 50/s, the
rate the p95 row is read at, every build had 0 %, and no passing step of
any build had any error.

- Errors read at the measured rate (50/s, or any passing step):
  not worse for either → Phoenix **replace Rails**, Go **replace Rails**.
- Errors read literally over the whole ladder: worse for both →
  ≥ 2 wins with errors failing → **no clear answer** for both.

The first reading matches how "error rate" was read when the rule was
applied above (every scenario 0 %). The second exists only because the
ladder now runs far past every build's top. Which one C17 means is the
owner's call. Neither decides here (contaminated).

### At 0 ms (supplementary, bench:C7)

All from `ceiling/latency0/`, one session per build. Go's peak is
confirmed by `ceiling/latency0-go-extra/` (12800/s fails 5 of 5).

| scenario | metric | rails | phoenix | phoenix ratio | go | go ratio |
|---|---|---|---|---|---|---|
| slot page | p95 ms (50/s) | 10.7 | 6.7 | 10.7 ÷ 6.7 = 1.60 | 2.4 | 10.7 ÷ 2.4 = **4.46** |
| slot page | peak within budget /s | 400 | 1600 | 1600 ÷ 400 = **4.0** | 6400 | 6400 ÷ 400 = **16.0** |
| single booking | POST p95 ms | 46.9 | 10 | 46.9 ÷ 10 = **4.69** | 4.2 | 46.9 ÷ 4.2 = **11.17** |
| 50-way race | POST p95 ms | 86.7 | 22.7 | 86.7 ÷ 22.7 = **3.82** | 26.5 | 86.7 ÷ 26.5 = **3.27** |

Wins: Phoenix 3 of 3, Go 3 of 3. Booking and race errors are 0 % for
every build; the slot page's whole-ladder errors are Rails 9.3, Phoenix
34.5, Go 0. At 50/s and at every passing step, 0 % for all three.
Measured-rate reading: both **replace Rails**. Literal reading: Go
**replace Rails** (0 ≤ 9.3), Phoenix **no clear answer**.

### True peak or lower bound

| build | 50 ms peak | 0 ms peak | what stops it at the next step |
|---|---|---|---|
| rails | 200/s, **true** (400 fails 5 of 5) | 400/s, **true** (800 fails 5 of 5) | 50 ms: 30 Puma threads × ~80 ms ≈ 375/s, ~4 cores used; 0 ms: CPU, machine saturated |
| phoenix | 800/s, **true** (1600 fails 5 of 5) | 1600/s, **true** (3200 fails 5 of 5) | CPU: BEAM 7.5–7.9 cores, machine ~9.2 of 10; then the DB pool (10) drops requests |
| go | 1600/s, **true under this harness** (3200 fails 5 of 5) | 6400/s, **true under this harness** (12800 fails 5 of 5) | not CPU (≤ 2 cores): its calendar client (Go's default transport, 2 idle connections per host) dials the fake for most calls, ~15,000 sockets sit in TIME_WAIT, macOS's 16,384 ephemeral ports run out and connects fail machine-wide |

Phoenix's 50 ms peak is lower than in `phoenix-tail.md` (1600/s, then a
lower bound): there 1600/s passed at p95 121 ms (84.5–161) with no memory
sampling. Here it failed in all five runs, in the three before the
foreign builds as well. 1600/s at 50 ms is on Phoenix's edge, so 800 is
true but conservative. The deciding peak ratio stays ≥ 4 either way.

Go's ceiling in both modes is a port-range ceiling caused by its own
client configuration, not a CPU limit. It is a real property of the
build as configured, but a larger idle pool per host would likely move
it a long way; that build change was not made here.

Contamination measured per run and step: `ceiling/contamination.md`.
Foreign load was ≤ 0.3 cores at every deciding step and moves no peak;
the label stays until a quiet rerun, as 50 ms Rails and Phoenix runs
1–3 were not sampled.
