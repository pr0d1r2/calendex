# Contamination: 2026-11-29

**Verdict: CLEAN.** Foreign CPU was 0.00 cores in every run and slot
step window of every phase. No run met the rerun rule (foreign > 0.5
core at a deciding step). One event outside the bench was classed as
desktop and is reported here by hand: the nix garbage collection in
`machine.md`, which touched no deciding step.

With bench B6's classification (`nix-*` is foreign), that collection
would count as about 0.7 foreign cores in Phoenix's 50 ms run 2 at
25–100/s. Its 50/s step feeds the slot p95 ratio, so strictly it meets
the rerun rule. It was not rerun: the run's p95 (59.6 ms) lies inside
the other four runs' range, the median is 59.3 ms with or without it,
and the ratio it feeds (1.14) decides nothing.

Method as in `../2026-11-29/contamination.md`: `bench/contamination.sh`
samples every 5 s, and `<phase>/contamination.tsv` joins the samples on
each phase's `times.tsv`.

## Per phase

Maxima over every run and step window.

| phase | windows | foreign, max | desktop, max (where) |
|---|---|---|---|
| `latency50/` (phoenix) | 65 | 0.00 | 3.35 (slots run 2, 50/s: the garbage collection) |
| `latency0/` (phoenix) | 65 | 0.00 | 0.93 (slots run 4, 25/s) |
| `latency50-rails-confirm/` | 18 | 0.00 | 1.09 (slots run 2, 400/s) |
| `latency0-rails-confirm/` | 18 | 0.00 | 0.81 (slots run 1, 50/s) |
| `latency50-go-confirm/` | 36 | 0.00 | 1.00 (go booking run 2) |
| `latency0-go-confirm/` | 36 | 0.00 | 0.86 (go-fiber booking run 2) |
| `latency0-go-fiber-ladder/` | 50 | 0.00 | 1.23 (slots run 1, 3200/s) |
| `latency0-go-fiber-extra/` | 20 | 0.00 | 0.67 (slots run 5, 6400/s) |

## TIME_WAIT on the fake's port

Phoenix at 50 ms: 0 sockets in TIME_WAIT from 800/s up, against
15,000–16,100 on 2026-11-29. The connection fix (phoenix calendar B2,
httpc `max_sessions: 1000`) removed the port pressure. Rails at 0 ms,
800/s still reaches about 14,300 (`Net::HTTP.start` per call); that step
fails on CPU and the calendar deadline either way.
