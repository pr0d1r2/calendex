# Effort log

One row per worker per wave (root C11). Turns are the worker's tool calls;
refusals are commits the gate refused; defects are bugs found after the
gate went green. Waves: `wave-1` = M1 workers (fixtures, bench); Rails,
Phoenix and Go waves follow the hub graph.

| date | wave | build | node | tool calls | refusals | defects after green | wall time | notes |
|---|---|---|---|---|---|---|---|---|
| 2026-11-22 | wave-1 | - | bench (T1) | 51 | 1 | 2 | 10 min | refusal: name guard had no denylist in worktree (B2); defects: k6 html `.each` TypeError, a throw ended the run green after 12 checks |
