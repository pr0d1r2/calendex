# Contamination: 2026-11-29

**Verdict: CLEAN.** Foreign CPU was at most 0.04 cores in any run or
slot step of any published phase, and 0.00 at every deciding step. No
run met the rerun rule (foreign > 0.5 core at a deciding step), so no
run was rerun for contamination. The one rerun in this directory was
for power, not contamination: go-fiber's 50 ms extra ladder
(`machine.md`).

Unlike the 2026-11-22 ceiling run, every published run was sampled. The
sampler is now part of the bench (`bench/contamination.sh`, run by
`bench/bench.sh` from the fake's start to the last run).

## Method

- `contamination.sh sample` logged every process above 1 % CPU every
  5 s (`ts|loadavg1|pid|ppid|pcpu|rss_kb|command`, `contamination.log`).
  It also logged the TCP sockets in TIME_WAIT with an end on the fake
  Google's port 3110 (`timewait.log`). Both logs stay local, because
  commands name local paths.
- `contamination.sh report` joined them on each phase's `times.tsv`
  into `<phase>/contamination.tsv`: one row per run and per slot step,
  giving ticks, mean load1, mean cores per class, the top foreign
  command and TIME_WAIT mean/max.
- Classes are as in `../2026-11-22/ceiling/contamination.md`, with two
  additions that `bench/README.md` lists. A process whose parent in the
  same tick is bench counts as bench (Solid Queue under Puma, `go build`
  under `run.sh`). The bench's own `footprint` sampler and Mailpit also
  count as bench.
- `ps` pcpu is a decaying average. The figures guide; they do not audit.

## Per phase

Means over runs (`-` rows of `contamination.tsv`); maxima over every
run and step window.

| phase | windows | foreign, max | foreign, mean per run | desktop, max | desktop, mean per run | claude, max |
|---|---|---|---|---|---|---|
| `latency50/` | 245 | 0.01 (Rails slots run 5, 6400/s: node) | 0.000 | 3.29 (Rails race run 2, one 5 s tick) | 0.30 | 0.17 |
| `latency50-go-extra/` | 40 | 0.00 | 0.000 | 0.92 (go-fiber run 2, 6400/s) | 0.31 | 0.05 |
| `latency0/` | 245 | 0.04 (Rails slots run 3, 1600/s: ruby) | 0.000 | 2.52 (Go race run 2, two ticks) | 0.69 | 0.12 |
| `latency0-go-extra/` | 40 | 0.00 | 0.000 | 1.47 (go-fiber run 4, 25600/s) | 0.54 | 0.06 |

The 0.04-core `ruby` is most likely a Rails helper process whose
command line holds neither the worktree path nor a bench name, which
puts it in the foreign class wrongly. It is negligible either way.

## Deciding steps

Deciding step = the peak step and the first failing step above it.
Figures are the range over the 5 runs, in mean cores.

| latency | build | step | bench | foreign | desktop |
|---|---|---|---|---|---|
| 50 ms | rails | 200 (peak) | 1.5–1.6 | 0.00 | 0.2–0.3 |
| 50 ms | rails | 400 (fails) | 3.4–3.9 | 0.00 | 0.3–0.5 |
| 50 ms | phoenix | 800 (peak) | 3.3–3.7 | 0.00 | 0.1–0.2 |
| 50 ms | phoenix | 1600 (fails) | 8.8 | 0.00 | 0.2–0.3 |
| 50 ms | go | 6400 (peak) | 3.6–4.0 | 0.00 | 0.0–0.2 |
| 50 ms | go | 12800 (fails, extra) | 8.5–8.8 | 0.00 | 0.1–0.2 |
| 50 ms | go-fiber | 6400 (peak) | 3.6–3.8 | 0.00 | 0.0–0.3 |
| 50 ms | go-fiber | 12800 (fails, extra) | 7.9–8.4 | 0.00 | 0.4–0.6 |
| 0 ms | rails | 400 (peak) | 4.0–5.6 | 0.00 | 0.5–1.2 |
| 0 ms | rails | 800 (fails) | 7.9–8.1 | 0.00 | 0.7–0.9 |
| 0 ms | phoenix | 800 (peak, 4 runs) | 2.7–3.4 | 0.00 | 0.3–0.4 |
| 0 ms | phoenix | 1600 (fails in 4, peak in 1) | 7.5–8.7 | 0.00 | 0.4–1.5 |
| 0 ms | go | 6400 (peak) | 3.2–3.5 | 0.00 | 0.3–0.4 |
| 0 ms | go | 12800 (fails, extra) | 8.2–8.5 | 0.00 | 0.4–0.5 |
| 0 ms | go-fiber | 6400 (peak) | 2.9–3.2 | 0.00 | 0.3–0.7 |
| 0 ms | go-fiber | 12800 (fails, extra) | 6.9–8.5 | 0.00 | 0.4–1.4 |

Every failing step above a peak ran with the bench itself at 7.5–8.8
cores of 10. The bench means k6, the server, PostgreSQL and the fake
together. Each failure is the bench's own saturation, not
contamination. Desktop processes (WindowServer, the aerial wallpaper,
iTerm) never exceeded 1.5 cores at a deciding step.

## Desktop is not foreign

Desktop load is part of the machine as configured, as in every earlier
run. The two desktop peaks above 2 cores (3.29 and 2.52) fell on one or
two 5 s ticks of a race run. A race lasts a few seconds, so its window
holds 1–2 ticks. In those runs the race was still exactly 1 × 303 and
49 × 409, and its p95 sat inside the other runs' range.

## Power

The machine ran on AC for every published run. It went to battery at
12:46:12 CET, during the 50 ms extra ladder, and came back at 13:22.
The go-fiber extra runs made on battery (runs 2–5; run 1 ended at the
unplug) were set aside. All five were rerun on AC (`machine.md`). The
0 ms phase started at 12:54 on battery and was stopped and discarded
within its first run. It ran again in full from 13:22 on AC.

## Fake Google TIME_WAIT (bench:C6)

This is new in this run: sockets in TIME_WAIT with an end on :3110,
the median over runs of each step's mean (max over runs in
`contamination.tsv`). macOS gives outgoing connections 16,384
ephemeral ports (49152–65535), and a closed one waits 2 × MSL = 30 s.

| step /s | rails 50 | phoenix 50 | go 50 | go-fiber 50 | rails 0 | phoenix 0 | go 0 | go-fiber 0 |
|---|---|---|---|---|---|---|---|---|
| 50 | 1134 | 238 | 12 | 9 | 1143 | 0 | 0 | 1 |
| 200 | 4522 | 3451 | 61 | 54 | 4624 | 0 | 2 | 0 |
| 400 | 8762 | 7968 | 0 | 0 | 9068 | 1 | 0 | 0 |
| 800 | 11369 | 15016 | 0 | 0 | 12354 | 10 | 0 | 0 |
| 1600 | 10517 | 15682 | 0 | 0 | 10362 | 1209 | 0 | 0 |
| 3200 | 9588 | 15542 | 0 | 0 | 8098 | 7846 | 0 | 0 |
| 6400 | 9062 | 15595 | 0 | 0 | 8006 | 9260 | 0 | 0 |
| 12800 (extra) | - | - | 46 | 0 | - | - | 43 | 8 |

- **Rails** opens one connection per free/busy call (`Net::HTTP.start`
  per request in `rails/packs/calendar/app/models/calendar/http.rb`).
  TIME_WAIT ≈ delivered rate × 30 s: ~385/s → ~11,500. Rails' ceiling
  is its threads (50 ms) or its CPU (0 ms), well below the port range,
  so the churn costs it no peak.
- **Phoenix** keeps 2 keep-alive sessions and sends every call beyond
  them over a one-shot connection (phoenix calendar V4). At 0 ms, 2
  sessions carry up to 800/s, so almost nothing churns. At 50 ms each
  call holds a session for 50 ms, so most calls go one-shot. From
  800/s up, TIME_WAIT sits at ~15,000–16,100, within ~300 of the
  16,384-port range. Phoenix's 50 ms deciding step (1600/s) ran pinned
  there. It also ran at ~8.8 cores (machine ~9.2), so CPU alone can
  explain the failure. This run cannot separate the two causes. Phoenix
  turns a failed free/busy call into a page without busy times plus a
  notice (root V5), with status 200. Port exhaustion would therefore
  show as wrong pages, not as errors, and `slots.js` does not check page
  content. Not verified here: a candidate follow-up for the phoenix
  calendar node.
- **Go and go-fiber** reuse pooled connections (go calendar V4/B1):
  zero TIME_WAIT through 6400/s at both latencies. The few hundred seen
  at 100–200/s and between runs are idle pool connections the fake
  closes. The 2026-11-22 ceiling of ~15,000 TIME_WAIT and port
  exhaustion at 3200/s (50 ms) is gone. Go's ceiling is now the
  machine's CPU.
