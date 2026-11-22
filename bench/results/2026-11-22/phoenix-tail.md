# Phoenix slot page tail

Follow-up to the run of 2026-11-22 (`summary.md`, `verdict.md`): the
cause of Phoenix's 250–300 ms slot page tail, and the slot page rerun
with the fix. The original results beside this file are unchanged.

- machine: Mac16,12, Apple M4, 10 cores, macOS 26.7.2 (`machine.md`)
- versions: as `versions.md` (k6 v2.0.0, Elixir 1.19.7, OTP 28,
  PostgreSQL 18.7); Phoenix settings as `config-phoenix.md` (root C8)
  plus the calendar node's httpc profile below
- fake Google 50 ms (root V13), calendar connected (bench:T6), one build
  running (bench:C3); `bench/run.sh phoenix`, then `bench/slots.js` with
  its defaults, 5 runs. Memory was not sampled in this rerun.

## Cause

The calendar node called the fake Google through OTP `:httpc`'s default
profile: `max_sessions` 2, `max_keep_alive_length` 5. httpc hands a new
request to the keep-alive connection with the shortest queue while that
queue is ≤ 5 (inets `httpc_manager:select_session/2`), even when a call
is already in flight on it. A slot page's free/busy call then waits
behind up to 5 others of 50 ms each: 100–300 ms. Once every keep-alive
connection is 6 deep, further calls get one-shot connections and pay no
wait. So a roughly fixed number of calls per second (the 2–3 keep-alive
connections × ~20 calls/s each) queue whatever the offered rate: that
was most of the traffic at 100/s, and under 5 % only from 800/s.

Seen live at a fixed 100/s: `:httpc.which_sessions/0` showed 3
keep-alive sessions with queue lengths `[6, 6, 6]`.

Rails and Go show no such tail because their clients never put a
request on a busy connection. Rails opens one `Net::HTTP.start` per
call (`rails/packs/calendar/app/models/calendar/http.rb`). Go's default
`http.Transport` (`go/internal/calendar/calendar.go`) takes an idle
connection or dials a new one.

## Fix

`phoenix/lib/calendar/http.ex`: every call goes through the node's own
httpc profile `:calendex_calendar`, started at boot
(`Calendex.Calendar.start_client/0`), with `max_keep_alive_length: 0`.
An idle keep-alive connection is reused. A busy one never takes another
call, which gets a new connection instead. calendar:V4 and B1 in
`phoenix/lib/calendar/SPEC.md`. The regression test runs 8 concurrent
calls to a 150 ms server after one warm call: 912 ms before the fix, under
300 ms after.

## Fixed rate 100/s, 30 s (one run each)

| | p50 ms | p90 ms | p95 ms | p99 ms | max ms | ≥ 150 ms per s |
|---|---|---|---|---|---|---|
| before | 88.2 | 245 | 273 | 297 | 309 | 34.2 |
| after | 56.8 | 58.6 | 59.0 | 59.8 | 61.2 | 0 |

| ms | before | after |
|---|---|---|
| 50–99 | 1612 (53.7 %) | 3000 (100 %) |
| 100–149 | 328 (10.9 %) | 0 |
| 150–199 | 371 (12.4 %) | 0 |
| 200–249 | 420 (14.0 %) | 0 |
| 250–299 | 259 (8.6 %) | 0 |
| 300–349 | 11 (0.4 %) | 0 |

## Slot page ladder, 5 runs

Each cell: median (min-max) over the runs; "p95 ≤ 200 in" counts runs
whose step passed bench:C5 (p95 ≤ 200 ms, errors ≤ 1 %, ≥ 95 %
delivered).

Before (the published run, `phoenix/slots-<n>.row.json`):

| rate /s | p50 ms | p95 ms | p99 ms | delivered /s | p95 ≤ 200 in |
|---|---|---|---|---|---|
| 25 | 62 (61.6-62.5) | 67.9 (67.7-69) | 70.2 (70-70.6) | 25 (25-25) | 5 of 5 |
| 50 | 61.4 (59.4-66.1) | 81.7 (64.2-91.8) | 93 (73-94.4) | 50 (50-50) | 5 of 5 |
| 100 | 85.1 (82-88.3) | 270 (268-271) | 296 (295-298) | 100 (100-100) | 0 of 5 |
| 200 | 55.5 (55.3-55.7) | 248 (243-249) | 280 (278-288) | 200 (200-200) | 0 of 5 |
| 400 | 54.7 (54.6-54.7) | 202 (201-203) | 289 (281-298) | 400 (400-400) | 0 of 5 |
| 800 | 54.6 (54.6-54.7) | 106 (106-106) | 297 (291-303) | 800 (800-800) | 5 of 5 |
| 1600 | 125 (80.2-154) | 270 (160-320) | 374 (279-441) | 1600 (1594-1600) | 1 of 5 |

After the fix:

| rate /s | p50 ms | p95 ms | p99 ms | delivered /s | p95 ≤ 200 in |
|---|---|---|---|---|---|
| 25 | 63.6 (63.3-64.2) | 68.9 (68.5-69.4) | 71.1 (70.8-71.9) | 25 (25-25) | 5 of 5 |
| 50 | 60.7 (60.3-61.2) | 64.1 (64-65) | 65.6 (65.5-66.7) | 50 (50-50) | 5 of 5 |
| 100 | 56.9 (56.8-57.1) | 59 (58.9-59.4) | 59.9 (59.7-60.5) | 100 (100-100) | 5 of 5 |
| 200 | 54.6 (54.5-54.8) | 56.2 (55.9-56.5) | 57 (56.5-57.1) | 200 (200-200) | 5 of 5 |
| 400 | 54.4 (54.4-54.5) | 55.8 (55.8-55.9) | 56.6 (56.4-56.7) | 400 (400-400) | 5 of 5 |
| 800 | 54.5 (54.5-54.5) | 56 (55.8-56.1) | 61 (60.6-61.6) | 800 (800-800) | 5 of 5 |
| 1600 | 61.6 (59.8-82.8) | 121 (84.5-161) | 160 (110-199) | 1600 (1600-1600) | 5 of 5 |

| | p50 ms (50/s) | p95 ms (50/s) | p99 ms (50/s) | max throughput /s | peak within budget /s | errors % |
|---|---|---|---|---|---|---|
| before | 61.4 (59.4-66.1) | 81.7 (64.2-91.8) | 93 (73-94.4) | 1596 (1594-1600) | 800 (800-1600) | 0 (0-0) |
| after | 60.7 (60.3-61.2) | 64.1 (64-65) | 65.6 (65.5-66.7) | 1600 (1600-1600) | 1600 (1600-1600) | 0 (0-0) |

The steps are now monotonic: every step passes in every run, so
"top passing rate" and "highest rate below which every step passes"
both give 1600/s, the scenario's top step and a lower bound.

## Root C17, recomputed for Phoenix

The rule and its reading are as in `verdict.md`. Only the slot page row
changes. Booking and race are the published numbers and were not rerun.

| scenario | metric | rails | phoenix | ratio | win |
|---|---|---|---|---|---|
| slot page | p95 ms (50/s) | 68.5 | 64.1 | 68.5 ÷ 64.1 = 1.07 | no |
| slot page | peak within budget /s | 200 | 1600 | 1600 ÷ 200 = 8.0 | **yes** |
| single booking | POST p95 ms | 89.7 | 70.3 | 89.7 ÷ 70.3 = 1.28 | no |
| 50-way race | POST p95 ms | 195 | 278 | 195 ÷ 278 = 0.70 | no |

Wins: 1 of 3. Errors 0 ≤ 0 and gaps 17 ≤ 22 still hold, so the result
is unchanged: **no clear answer**. What changes is how firm the slot
page win is: before, it stood only under C5's "top passing rate"
reading (800 ÷ 200 = 4.0); read as "every step below passes", Phoenix's
peak was 50/s and it won nothing. Now both readings give 1600 ÷ 200 = 8.0.

The race also sends its free/busy calls through this client: 50 POSTs
at once, so the default profile would have queued up to 6 deep on each
keep-alive connection. Its published tail (p50 78.5 ms, p95 278 ms,
p99 331 ms) has the same shape, but it was not rerun here. To count as
a second win, Phoenix's race POST p95 would need to be ≤ 195 ÷ 2 =
97.5 ms.
