# Machine: 2026-11-29

Same machine as 2026-11-29: Mac16,12, Apple M4, 10 cores (4
performance, 6 efficiency), 16 GiB, macOS 26.7.2. k6 ran on the same
machine as the servers, PostgreSQL, Mailpit and the fake Google. Each
phase directory has its own `machine.md` with the start and end power
source (bench B5).

| item | value |
|---|---|
| window | 00:54–03:30 CET |
| power | AC throughout: 469 `pmset` samples, none on battery |
| disk free | ≥ 15.6 GB from the second phase on |
| thermal | no warnings |

## Incident: nix garbage collection, 01:00:08–01:01:09 CET

A `nix-collect-garbage --delete-older-than 30d` that the bench did not
start (parent pid 1, a scheduled job) ran for 61 s. It overlapped
Phoenix's 50 ms slot run 2 at the 25, 50 and 100/s steps only.

- **Load:** about 0.7 cores for the collector, and with fseventsd and
  Finder reacting to it, about 2–3 cores together. `contamination.tsv`
  shows it as desktop (3.35 cores at run 2, 50/s), not foreign: the
  sampler's regex matches `nix` and `nix-daemon` exactly, and misses
  `nix-collect-garbage`. That is bench B6.
- **Effect on results:** run 2's p95 at 50/s (59.6 ms) lies inside the
  other runs' range, and the step median is 59.3 ms with or without it.
  No deciding step was affected.
- **Effect on the run:** the collection removed the dev shell's store
  paths. The next five phases failed in `run.sh` within about 4 s each,
  before any load. Their empty directories were deleted and all five
  were rerun; every rerun succeeded. `latency50/versions.md` was written
  after the collection and read the system ruby, so its toolchain rows
  were corrected by hand (noted in that file).
