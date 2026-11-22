# Fake Google headroom

Before trusting the ceiling runs (bench:C7), the fake Google was loaded
alone, with nothing else of the bench running: the release binary
(`fixtures/target/release/fake-google`, as `bench/fake-google.sh start`
runs it) on port 3119, so process-compose's fake on 3110 stayed up, and
`bench/fake_google.js` posting the slot page's free/busy request (one
week, `primary`) at 1600, 3200, 6400 and 12800/s, 20 s per step.

- 2026-11-22 17:11–17:13 CET, Mac16,12, Apple M4, 10 cores, macOS 26.7.2
  (`../machine.md`); load average 1.99 before, 3.49 after
- k6 v2.0.0; the fake from this commit's `fixtures/`
- CPU: one `ps -A` per second, CPU seconds of k6's process and the
  fake's over each step's inner 16 s (2 s cut at each end); 100 % = one
  core. "every process" sums every process on the machine (desktop
  included), out of 1000 %.
- k6 JSON and rows beside this file: `<mode>.json`, `<mode>.row.json`

## Results

Latency in ms is k6's `blocked + connecting + duration`: with a new
connection per request the TCP connect counts.

| mode | rate /s | delivered /s | dropped | p50 | p95 | p99 | errors | k6 CPU % | fake CPU % | every process % |
|---|---|---|---|---|---|---|---|---|---|---|
| 0 ms, keep-alive | 1600 | 1600 | 0 | 0.11 | 0.15 | 0.23 | 0 | 26 | 8 | 90 |
| 0 ms, keep-alive | 3200 | 3200 | 0 | 0.07 | 0.09 | 0.17 | 0 | 27 | 8 | 69 |
| 0 ms, keep-alive | 6400 | 6400 | 0 | 0.04 | 0.05 | 0.17 | 0 | 48 | 15 | 97 |
| 0 ms, keep-alive | 12800 | 12800 | 0 | 0.04 | 0.05 | 0.15 | 0 | 91 | 30 | 160 |
| 0 ms, new connection | 1600 | 1600 | 0 | 0.33 | 0.40 | 2.2 | 0 | 35 | 9 | 116 |
| 0 ms, new connection | 3200 | 3200 | 0 | 0.20 | 0.24 | 1.4 | 0 | 49 | 14 | 104 |
| 0 ms, new connection | 6400 | 6400 | 0 | 0.13 | 0.15 | 1.9 | 0 | 87 | 26 | 169 |
| 0 ms, new connection | 12800 | 12786 | 274 | 0.12 | 0.47 | 43.8 | 0 | 166 | 54 | 284 |
| 0 ms, keep-alive (11:21) | 12800 | 12801 | 0 | 0.04 | 0.05 | 0.14 | 0 | 91 | 30 | 143 |
| 0 ms, keep-alive (11:21) | 25600 | 25600 | 0 | 0.04 | 0.09 | 0.37 | 0 | 163 | 58 | 236 |
| 50 ms, keep-alive | 1600 | 1600 | 0 | 50.8 | 51.4 | 54.7 | 0 | 23 | 8 | 97 |
| 50 ms, keep-alive | 3200 | 3200 | 0 | 50.7 | 51.3 | 51.4 | 0 | 29 | 11 | 104 |
| 50 ms, keep-alive | 6400 | 6400 | 0 | 50.7 | 51.2 | 51.2 | 0 | 58 | 21 | 175 |
| 50 ms, keep-alive | 12800 | 12778 | 441 | 50.7 | 51.1 | 51.3 | 0 | 118 | 40 | 194 |

## Reading

- The two 11:21 rows came before the Go extra run (steps up to
  25600/s), from the same command with `FAKE_RATES=12800,25600`
  (`latency0-keepalive-25600.*`).
- At the ladder's top step, 6400/s, the fake answers at 0 ms in under
  0.2 ms p95 with keep-alive or with a new connection per request, using
  at most 26 % of one core; at 50 ms its p95 is 51.2 ms (fixtures:V3,
  ± 5 ms). It is not the limit of any step up to 6400/s.
- At twice the top step, 12800/s, the fake still keeps p95 under 0.5 ms
  (0 ms) and at 51.1 ms (50 ms) on at most 54 % of one core. k6 dropped
  0.1–0.2 % of its iterations there (VUs started late), so 12800/s is
  where k6 alone starts to lag, at under 2 of 10 cores.
- The builds' own clients differ: Rails opens one connection per call;
  Go's default transport keeps 2 idle connections per host and dials
  the rest; Phoenix reuses idle ones and dials when all are busy. The
  new-connection rows cover the worst of these: the fake accepts 6400
  new connections a second without a slower answer.
