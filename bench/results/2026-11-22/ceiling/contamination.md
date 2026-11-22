# Contamination analysis: ceiling rerun

Owner request, 2026-11-22: finish the ceiling rerun, label it
contaminated, and analyse the contamination. This file measures how much
foreign CPU ran during each run and slot step, and says which results it
can explain.

**Finding:** foreign load explains none of the peaks. Every deciding
step (the first failing step above each peak) ran with at most 0.3
foreign cores, and the same steps fail on the clean 0 ms runs or for a
non-CPU cause. The CONTAMINATED label stays, because the 50 ms Rails
runs and Phoenix runs 1–3 were not sampled. The measured runs show the
label does not change any peak or C17 ratio.

## Method

- A sampler outside the bench ran `ps` every 5 s from 09:08:36 to
  10:47:18 CET (1795680516–1795686438). It logged every process above
  1 % CPU: `ts|loadavg1|pid|ppid|pcpu|rss_kb|command`. That gave 15,876
  rows. It stopped when the run it watched exited, so the 0 ms Go phase
  (10:47–11:32) was not sampled.
- Each sample was matched to the runs and slot steps whose
  `[start_epoch_s, end_epoch_s]` in `latency50/times.tsv`,
  `latency0/times.tsv` and `latency0-go-extra/times.tsv` contain it.
- Each process was put into one of four classes:
  - **bench:** its command holds the agent worktree path (the BEAM
    release, `calendex-go`, the fake Google), or it starts with `k6`,
    `puma` or `postgres` (every database was `calendex_bench_*`).
  - **foreign:** rustc, cargo, clang, build scripts, nix, java, git,
    ruby or node outside the worktree.
  - **claude:** the agent sessions themselves.
  - **desktop:** everything else, such as Finder, WindowServer,
    fseventsd, Safari and Signal.
- Figures are mean cores (`pcpu / 100`) over the samples in a window.
  macOS `ps` pcpu is a decaying average, so treat them as a guide.

### Load average is not a contamination measure

Load1 read 8–12 during Rails' and Phoenix's top steps while foreign CPU
was 0. The bench's own runnable threads (BEAM schedulers, Puma threads,
k6) make up that load. The high load figures in `machine.md` show the
machine was busy. They do not show who was using it.

## 50 ms, slot ladder (sampled runs)

Foreign and bench figures are mean cores per step.

| run | step /s | bench | foreign | desktop | foreign top |
|---|---|---|---|---|---|
| phoenix 4 | 25 | 0.16 | 1.67 | 2.98 | rustc 0.8, java 0.5 |
| phoenix 4 | 800 (passed) | 6.97 | 0.82 | 1.18 | nix-daemon 0.6 |
| phoenix 4 | **1600 (failed)** | 8.25 | **0.16** | 0.56 | - |
| phoenix 5 | 25–100 | 0.1–0.4 | 2.8–4.3 | 1.2–1.4 | rustc up to 3.6 |
| phoenix 5 | 800 (passed) | 6.67 | 0.77 | 1.10 | rustc 0.8 |
| phoenix 5 | **1600 (failed)** | 7.99 | **0.30** | 0.75 | rustc 0.2 |
| go 1 | 25 | 0.07 | 1.97 | 1.19 | rustc 1.6 |
| go 1 | 1600 (passed) | 0.91 | 0.00 | 1.16 | - |
| go 1 | **3200 (failed)** | 1.83 | **0.01** | 1.21 | - |
| go 2–5 | **3200 (failed)** | 1.7–1.9 | **0.00** | 0.2–2.1 | - |

- **Phoenix, 1600/s failed:** the build itself used ~8 cores, with
  desktop about 0.6 more, so the machine was close to its 10 cores.
  Foreign load was 0.16–0.30 cores. The same step failed in runs 1–3,
  which are unsampled but have no foreign activity in `machine.md`'s
  30 s samples. So 1600/s fails through self-saturation, not
  contamination. `phoenix-tail.md` passed 1600/s without the memory
  sampler. That points at the bench's own instrumentation as the
  marginal cost, not at other sessions.
- **Phoenix, low steps:** rustc took up to 4.3 cores at 25–100/s. With
  bench using < 0.4 cores, there were still about 4 cores free. p95 at
  those steps (57–61 ms) sits at 50 ms fake plus about 8 ms, as in the
  clean runs. No visible effect.
- **Go, 3200/s failed:** about 1.8 cores in use and 0 foreign cores.
  The cause is ephemeral-port exhaustion (`verdict.md`, "True peak or
  lower bound"), not CPU. Contamination cannot explain it.

## 0 ms, Rails and Phoenix (all scenarios, sampled)

| build | scenario | foreign, mean per run | desktop |
|---|---|---|---|
| rails | slots, booking, race | ≤ 0.01 | 0.4–1.5 |
| phoenix | slots, booking, race, liveview_join | 0.00 | 0.1–0.4 |

The 0 ms Rails and Phoenix numbers are effectively clean of foreign
load. Desktop processes (Finder about 18 CPU-minutes over the window)
are part of the machine as configured. `machine.md` lists them.

## Not covered

| runs | why | other evidence |
|---|---|---|
| 50 ms Rails 1–5 | ran 08:16–08:41, before the sampler | nix evaluations 08:24–08:33 (`machine.md`). Peak 200/s matches the thread bound (30 threads ÷ ~80 ms ≈ 375/s, 400 fails), and Rails used no more than about 4 cores, so foreign CPU cannot be the limit. |
| 50 ms Phoenix 1–3 | before the sampler | none in `machine.md`'s 30 s samples |
| 0 ms Go, all | after the sampler stopped | git-remote-https 22 % at 10:58 only. Go's 0 ms ceiling is the port range, not CPU. |

## What this means for C17

- **No peak moves.** Every deciding step failed for a reason that
  foreign load did not cause: Rails' threads, Phoenix's own CPU, and
  Go's ports.
- **Passing steps are lower bounds on quality.** A step that passed
  under foreign load would pass on a quieter machine too. So the
  measured ratios (Phoenix 4×, Go 8× slot peak at 50 ms) do not
  overstate the challengers through contamination.
- **The label stays.** A rerun on a quiet machine is still needed
  before these numbers may decide C17, because about 40 % of the 50 ms
  runs were unsampled. The analysis predicts that rerun will give the
  same peaks.
