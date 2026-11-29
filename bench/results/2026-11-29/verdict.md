# Verdict: 2026-11-29

**CLEAN** (`contamination.md`): this run may decide root C17. Machine,
versions, configs and numbers: `machine.md`, `versions.md`,
`config-<build>.md`, `summary.md` and the phase directories. Tooling
gaps: `bench/parity.md`.

## The rule

Root C17, fixed by the owner on 2026-11-22 before any number:

> replace Rails ⇔ challenger ≥ 2× better on p95 | peak throughput in
> ≥ 2 of 3 scenarios, error rate ⊥ worse, open tooling gaps ≤ Rails'.
> else keep Rails; mixed → no clear answer.

The rule is applied as in `../2026-11-22/verdict.md`:

- Per scenario, a challenger wins when Rails' median p95 ÷ its median
  p95 ≥ 2, or its median peak ÷ Rails' ≥ 2.
- Booking runs at a fixed 5/s and the race is one burst of 50, so those
  two are judged on POST p95 alone.
- Each challenger is judged on its own (root C1: go and go-fiber are
  two challengers).
- Result: ≥ 2 wins with both other conditions met → **replace Rails**;
  0 wins → **keep Rails**; anything between → **no clear answer**.

Open tooling gaps (`bench/parity.md`): Rails 22, Phoenix 17, Go 14,
go-fiber 15. Every challenger is ≤ Rails.

## At 50 ms (deciding, bench:C7)

| scenario | metric | rails | phoenix | ratio | go | ratio | go-fiber | ratio |
|---|---|---|---|---|---|---|---|---|
| slot page | p95 ms at 50/s | 67.4 | 59.7 | 67.4 ÷ 59.7 = 1.13 | 55.4 | 67.4 ÷ 55.4 = 1.22 | 55.4 | 67.4 ÷ 55.4 = 1.22 |
| slot page | peak /s | 200 | 800 | 800 ÷ 200 = **4.0** | 6400 | 6400 ÷ 200 = **32** | 6400 | 6400 ÷ 200 = **32** |
| booking | POST p95 ms | 87.7 | 64.1 | 87.7 ÷ 64.1 = 1.37 | 58.6 | 87.7 ÷ 58.6 = 1.50 | 58.7 | 87.7 ÷ 58.7 = 1.49 |
| race | POST p95 ms | 181.2 | 76.8 | 181.2 ÷ 76.8 = **2.36** | 76.6 | 181.2 ÷ 76.6 = **2.37** | 78.6 | 181.2 ÷ 78.6 = **2.31** |

All peaks are true peaks: the next step fails in 5 of 5 runs, and for
go and go-fiber that is 12800/s in the extra ladder. Every challenger
wins 2 of 3 scenarios: the slot page by peak, and the race.

### Error rate, two readings (owner chose measured rate, 2026-11-29)

Booking and race: 0 % for every build in every run. The slot page has
two candidate numbers:

| reading | rails | phoenix | go | go-fiber |
|---|---|---|---|---|
| measured rate (50/s, and every passing step) | 0 | 0 | 0 | 0 |
| whole ladder 25–6400/s, median | 1.7 | 34.6 | 0 | 0 |

The whole-ladder figure counts requests shed above each build's peak.
Rails sheds little because it caps at ~387/s and queues the rest into
the p95. Phoenix drops requests from its DB pool queue at 3200/s and
above. Go and go-fiber shed nothing, even at 6400/s.

| challenger | wins | measured-rate reading | whole-ladder reading |
|---|---|---|---|
| phoenix | 2 of 3 | errors not worse → **replace Rails** | 34.6 > 1.7, worse → **no clear answer** |
| go | 2 of 3 | **replace Rails** | 0 ≤ 1.7 → **replace Rails** |
| go-fiber | 2 of 3 | **replace Rails** | 0 ≤ 1.7 → **replace Rails** |

Go and go-fiber replace Rails under either reading. Phoenix's result
depends on the reading. On 2026-11-29 the owner chose the measured-rate
reading (root C17): errors are compared at the step that sets the peak,
the same load the peak and p95 ratios come from. The whole-ladder
figure stays here as a separate finding about how each build fails
above its peak: Rails slows down, Phoenix sheds requests.

**Result (50 ms, deciding): Phoenix, go and go-fiber each replace
Rails.**

### How firm the wins are

- **Race, worst run vs Rails' best:** Rails' best race p95 is 172.7
  ms. The challengers' worst are Phoenix 84.0 (2.06×), Go 84.0
  (2.06×) and go-fiber 83.0 (2.08×). All are above 2×. On 2026-11-22
  the same check gave 1.79–1.86×, so the race win is firmer than
  before. It is still close to the line: Rails' race p95 is its least
  stable number (172.7–207.3 ms).
- **Slot page peak:** the ratios are 4× for Phoenix and 32× for each
  Go stack, far from the line. Phoenix's 1600/s fails in every run at
  50 ms (p95 203–434 ms, all delivered).
- **Booking:** no challenger wins it (1.37–1.50×).
- **Slot page p95 at 50/s:** no win (1.13–1.22×). All four sit on the
  50 ms fake floor.

## At 0 ms (supplementary, does not decide)

| scenario | metric | rails | phoenix | ratio | go | ratio | go-fiber | ratio |
|---|---|---|---|---|---|---|---|---|
| slot page | p95 ms at 50/s | 10.9 | 8.8 | 1.24 | 3.4 | **3.21** | 3.2 | **3.41** |
| slot page | peak /s | 400 | 800 | **2.0** | 6400 | **16** | 6400 | **16** |
| booking | POST p95 ms | 34 | 10.9 | **3.12** | 6.1 | **5.57** | 6.1 | **5.57** |
| race | POST p95 ms | 81.9 | 36 | **2.28** | 31.9 | **2.57** | 35.5 | **2.31** |

Wins: 3 of 3 for every challenger. Phoenix's peak ratio is exactly 2.0
(median 800; 1600/s passed in 1 of 5 runs). Whole-ladder slot errors:
Rails 4.6, Phoenix 45.2, go 0, go-fiber 0. Measured-rate reading (the
one C17 uses): all three **replace Rails**. Whole-ladder reading: go
and go-fiber **replace Rails**, Phoenix **no clear answer**.

## go vs go-fiber, head to head

Same module, same core below HTTP, same pool and settings. Only the
HTTP engine differs: chi on net/http vs Fiber v3 on fasthttp
(owner, 2026-11-22).

| measure | go 50 | go-fiber 50 | go 0 | go-fiber 0 |
|---|---|---|---|---|
| slot p95 ms at 50/s | 55.4 (55.4–55.8) | 55.4 (55.3–55.6) | 3.4 (3.3–3.4) | 3.2 (3.1–3.2) |
| slot peak /s | 6400, true | 6400, true | 6400, true | 6400, true |
| server CPU % at 3200/s | 90.3 (90–90.4) | 82.4 (81.9–82.4) | 81.6 (81.2–82) | 73.1 (72.7–73.4) |
| server CPU % at 6400/s | 213 (210–217) | 194 (194–198) | 176 (175–177) | 156 (156–158) |
| delivered /s at 12800 offered | 10068 (9628–12004) | 9780 (9562–10357) | 10622 (10245–11814) | 10431 (9567–10981) |
| p95 ms at 12800 offered | 252 | 265 | 250 | 254 |
| booking POST p95 ms | 58.6 (58.4–58.9) | 58.7 (58.3–58.8) | 6.1 (5.8–6.9) | 6.1 (5.7–6.5) |
| race POST p95 ms | 76.6 (73–84) | 78.6 (75.8–83) | 31.9 (26.3–42.4) | 35.5 (19.9–38.1) |
| race correct | 5 of 5 | 5 of 5 | 5 of 5 | 5 of 5 |
| memory, slot ladder MiB | 88.6 | 98.7 | 55.5 | 75.5 |
| open tooling gaps | 14 | 15 | 14 | 15 |

- **CPU:** fasthttp serves the same pages for 9–11 % less server CPU at
  3200 and 6400/s, at both latencies. The min–max ranges do not
  overlap. It is the one consistent engine difference.
- **Throughput:** that saving does not raise the peak on this machine.
  Both stacks top out at 6400/s, and at 12800/s the bottleneck is the
  shared machine (~8.9 of 10 cores, k6 ~1.8). The server uses only
  ~4–4.5 of those cores. Above the peak go delivered slightly more
  (10068 vs 9780/s at 50 ms), but the ranges overlap. A separate load
  machine would be needed to see whether Fiber's lower CPU per request
  turns into a higher ceiling.
- **Latency:** equal within noise in every scenario. The 0.2 ms slot
  p95 gap at 0 ms and the 2–4 ms race gaps lie within run-to-run
  spread.
- **Memory:** Fiber holds 10–20 MiB more on the slot ladder. Both stay
  under 100 MiB, about 1/20 of Rails.
- **Correctness:** go-fiber's first races are all correct, and its
  contract suite was green before every phase.

So the HTTP engine does not change any C17 outcome. go-fiber has one
gap more than go (`bench/parity.md`: a pooled `fiber.Ctx` kept past the
handler) and no measurable user-facing gain on this machine. Its only
measured advantage is server CPU.

## Caveats

- **k6 on the same machine.** At the Go stacks' 12800/s step, k6 took
  ~1.8 cores, and the machine was the limit, not the server. The Go
  peaks are true peaks of this harness. On a separate load generator
  they would likely be higher.
- **Phoenix, 50 ms, 1600/s:** its free/busy client churns one-shot
  connections, which leaves ~15,700 sockets in TIME_WAIT against
  16,384 ephemeral ports (`contamination.md`). A failed free/busy
  call renders a page without busy times, with status 200 (root V5),
  and `slots.js` checks status only. If ports ran out, some of
  Phoenix's 200s at 1600/s and above may be degraded pages. The
  1600/s step fails anyway, so its peak cannot be overstated, but
  this is not verified.
- **Rails' error figure** is low because it queues rather than sheds.
  The whole-ladder reading therefore favours the build that saturates
  first.
- **Desktop session** stayed up, at 0.3–0.7 cores mean per run.
- The 2026-11-22 caveats on core sizing, pool sizes, Phoenix's second
  free/busy call over the LiveView socket and build-order bias still
  apply (`../2026-11-22/verdict.md`).

## Addendum: rerun 2026-11-29

Wave 24 fixed Phoenix's connection churn and made `slots.js` count
degraded pages. The rerun (`../2026-11-29-rerun/verdict.md`) is CLEAN and
changes no C17 outcome. Phoenix's slot peak rose from 800 to 1600/s
(8× Rails), and its race win narrowed to 2.20×. The 1600/s failure
above was the connection churn, not the BEAM.
