# Booking and race rerun, all three builds

Follow-up to the run of 2026-11-22 (`summary.md`, `verdict.md`) and to
`phoenix-tail.md`. After Phoenix's calendar client stopped queueing
free/busy calls behind busy keep-alive connections (calendar:V4, B1 in
`phoenix/lib/calendar/SPEC.md`), only the slot page was rerun, for
Phoenix only. This rerun measures the single booking and the 50-way race
again for all three builds, in one session, so the three are compared
under the same conditions. The original results beside this file are
unchanged.

- machine: Mac16,12, Apple M4, 10 cores (4P + 6E), 16 GiB, macOS 26.7.2
  (`machine.md`)
- versions: `rerun/versions.md` (calendex 91eb0a0, k6 v2.0.0, PostgreSQL
  18.7, Ruby 3.4.12, Elixir 1.19.7 / OTP 28, Go 1.26.10); server
  settings `rerun/config-<build>.md` (root C8), the same as the original
  run's
- fake Google 50 ms (root V13; measured 52–53 ms per request in each
  config file), calendar connected (bench:T6); handed back to
  process-compose's 0 ms fake at the end
- one build running at a time (bench:C3), in the original order: Rails
  05:20–05:25, Phoenix 05:25–05:30, Go 05:30–05:35 CET
- command: `BENCH_OUT=bench/results/2026-11-22/rerun
  BENCH_SCENARIOS="booking race" bench/bench.sh 5`; each build got a
  fresh database, the seed, the connected calendar and a green contract
  suite (bench:V1) before its runs
- booking: `booking.js`, 5/s for 30 s; race: `run-race.sh` (`race.js`,
  50 VUs, one slot); 5 runs each, 10 s apart
- raw k6 JSON summaries and rows: `rerun/<build>/{booking,race}-<n>.json`
  and `.row.json`; the generated table: `rerun/summary.md`

## Machine state

| item | before (05:20) | after (05:35) |
|---|---|---|
| load average (1, 5, 15 min) | 2.63, 3.92, 4.62 | 2.24, 2.23, 2.97 |
| power | AC, 79 %, Low Power Mode off | AC |
| thermal (`pmset -g therm`) | no warning recorded | - |
| memory (`memory_pressure`) | 44 % free | - |

The three builds were built (`bench/run.sh`, then `bench/stop.sh`)
before the measured session, so each `run.sh` call inside it had
nothing to recompile; it ran before its build's first measured run, as
in the original bench. No build or test
suite of this worker ran during the session. PostgreSQL, Mailpit and
process-compose ran from the main checkout; no other server listened on
3101–3103 at the start. The desktop session stayed up as in the
original run (WindowServer ~30 %, Safari web content up to ~35 %, the
aerial wallpaper ~15 %, iTerm ~11 %, Claude CLI sessions ~10–25 % of one
core). Other worktrees existed on the machine; only the start and end
of the session were checked for their activity.

## Results

Each cell: median (min-max) over 5 runs, in ms. "orig." is the
published run (`summary.md`).

### Single booking, POST

| build | p50 | p95 | p99 | orig. p95 | flow p95 | errors % |
|---|---|---|---|---|---|---|
| rails | 67.8 (67.5-76.7) | 92.6 (82.7-125) | 111 (102-152) | 89.7 (85.8-109) | 192 (178-233) | 0 |
| phoenix | 65.3 (63.2-65.9) | 70.8 (69.9-71.3) | 72 (71.2-72.6) | 70.3 (69.6-71.1) | 146 (144-147) | 0 |
| go | 58.8 (58.2-59.6) | 60.8 (60.5-61.2) | 61.4 (61.1-63.4) | 60.6 (60.6-60.7) | 118 (118-119) | 0 |

### 50-way race, POST

| build | p50 | p95 | p99 | orig. p95 | 303 / 409 / other per run | errors % |
|---|---|---|---|---|---|---|
| rails | 136 (121-164) | 217 (190-236) | 229 (191-266) | 195 (186-219) | 1 / 49 / 0 in 5 of 5 | 0 |
| phoenix | 87.4 (79.1-100) | 93.8 (85.1-106) | 94.3 (86-107) | 278 (271-279) | 1 / 49 / 0 in 5 of 5 | 0 |
| go | 81.5 (79.9-93.9) | 90.6 (87.7-103) | 91.7 (88.5-103) | 88.1 (79.5-99.9) | 1 / 49 / 0 in 5 of 5 | 0 |

Per run, race POST p95 ms (run 1 to 5):

| build | 1 | 2 | 3 | 4 | 5 | median |
|---|---|---|---|---|---|---|
| rails | 227.3 | 190.0 | 201.4 | 236.1 | 216.5 | 216.5 |
| phoenix | 105.9 | 86.3 | 96.1 | 93.8 | 85.1 | 93.8 |
| go | 102.7 | 94.5 | 90.6 | 87.7 | 88.0 | 90.6 |

Race correctness (root V2, bench:V2): every one of the 15 runs gave
exactly 1 × 303 and 49 × 409, no other status.

## What changed

- **Phoenix race**: p95 278 → 93.8 ms, p99 331 → 94.3 ms; p50 78.5 →
  87.4 ms. The tail of calls queued behind busy keep-alive connections
  is gone; every POST now pays one fake Google call, so p50 and p95 sit
  close together, as Go's do.
- **Phoenix booking**: unchanged (70.3 → 70.8 ms p95). At 5/s a call
  rarely found its connection busy, so the old client barely queued.
- **Rails and Go**: within the spread of the original run in both
  scenarios. Rails' race p95 median moved 195 → 216.5 ms, inside its
  original range (186–219) and with a range of its own of 190–236: the
  least stable number in the table.

## Suspect or soft numbers

- **Rails booking run 1** (p95 124.6 ms, p50 76.7 ms) is the first load
  after the server started; runs 2–5 give 82.7–96.5 ms. The median
  (92.6) does not depend on it.
- **The race is one burst of 50 POSTs per run**, so its p95 is roughly
  the 48th of 50 times and its p99 the 50th: each run's tail is a
  handful of requests.
- **Memory** is lower for every build than in `summary.md` (Rails ~1660
  vs ~1980 MiB, Phoenix ~190 vs ~305, Go ~16 vs ~32 at booking) because
  here the slot page ladder did not run first and grow the heaps. It is
  not comparable with the published memory column, and C17 does not use
  it.
- **Slot page numbers are not from this session**: Rails' and Go's are
  the published run's (02:55–04:14), Phoenix's the `phoenix-tail.md`
  rerun. The C17 recomputation below therefore mixes sessions for that
  scenario; its deciding ratio (8.0 on peak throughput, against a
  2.0 threshold) is far from the line either way.

## Root C17, recomputed

The rule and its mechanical reading are as in `verdict.md`: a scenario
is won when Rails' median p95 ÷ the challenger's ≥ 2, or the
challenger's median peak within budget ÷ Rails' ≥ 2; booking and race
are decided on POST p95 alone. Errors are 0 % for every build in every
scenario and run, so "error rate not worse" holds; open tooling gaps
are 22 (Rails), 17 (Phoenix), 14 (Go) as in `verdict.md`, both ≤ Rails'.

### (a) Published numbers, with Phoenix's slot page rerun

Slot page from `summary.md`, Phoenix's from `phoenix-tail.md`; booking
and race from `summary.md`.

| scenario | metric | rails | phoenix | phoenix ratio | go | go ratio |
|---|---|---|---|---|---|---|
| slot page | p95 ms (50/s) | 68.5 | 64.1 | 68.5 ÷ 64.1 = 1.07 | 56.6 | 68.5 ÷ 56.6 = 1.21 |
| slot page | peak within budget /s | 200 | 1600 | 1600 ÷ 200 = **8.0** | 1600 | 1600 ÷ 200 = **8.0** |
| single booking | POST p95 ms | 89.7 | 70.3 | 89.7 ÷ 70.3 = 1.28 | 60.6 | 89.7 ÷ 60.6 = 1.48 |
| 50-way race | POST p95 ms | 195 | 278 | 195 ÷ 278 = 0.70 | 88.1 | 195 ÷ 88.1 = **2.21** |

- Phoenix: 1 of 3 (slot page) → **no clear answer**.
- Go: 2 of 3 (slot page, race) → **replace Rails**.

### (b) Same-session numbers where available

Slot page as in (a); booking and race from this rerun (Rails' race
median unrounded, 216.5).

| scenario | metric | rails | phoenix | phoenix ratio | go | go ratio |
|---|---|---|---|---|---|---|
| slot page | p95 ms (50/s) | 68.5 | 64.1 | 68.5 ÷ 64.1 = 1.07 | 56.6 | 68.5 ÷ 56.6 = 1.21 |
| slot page | peak within budget /s | 200 | 1600 | 1600 ÷ 200 = **8.0** | 1600 | 1600 ÷ 200 = **8.0** |
| single booking | POST p95 ms | 92.6 | 70.8 | 92.6 ÷ 70.8 = 1.31 | 60.8 | 92.6 ÷ 60.8 = 1.52 |
| 50-way race | POST p95 ms | 216.5 | 93.8 | 216.5 ÷ 93.8 = **2.31** | 90.6 | 216.5 ÷ 90.6 = **2.39** |

- Phoenix: 2 of 3 (slot page, race) → **replace Rails**.
- Go: 2 of 3 (slot page, race) → **replace Rails**.

### How firm the race win is

| check | phoenix | go |
|---|---|---|
| challenger's rerun median vs Rails' published median | 195 ÷ 93.8 = 2.08 | 195 ÷ 90.6 = 2.15 |
| challenger's worst run vs Rails' best run (rerun) | 190 ÷ 105.9 = 1.79 | 190 ÷ 102.7 = 1.85 |
| run pairs (5 × 5, rerun) with Rails ÷ challenger ≥ 2 | 22 of 25 | 23 of 25 |

The race is the only scenario besides the slot page that either
challenger wins, and it rests on medians: neither challenger's worst
run is 2× Rails' best. Phoenix and Go are now equally firm there (93.8
vs 90.6 ms, overlapping ranges). Booking stays far from 2× for both
(1.31 and 1.52): it is dominated by the 50 ms fake Google call that
every build pays.

### Which reading is honest

(b). Reading (a) takes Phoenix's race from a client with a known,
since-fixed defect and its slot page from the fixed one, so it judges
two different Phoenix builds at once. In (b) all three builds ran the
deciding race and booking under the same conditions, within 15 minutes,
in the same order as the original run. The one mixed-session row is the
slot page, whose deciding ratio is 8.0 for both challengers. Under (b)
both challengers meet C17's "replace Rails"; Phoenix's second win
holds even against Rails' better published race median (2.08), but,
like Go's, only on medians.
