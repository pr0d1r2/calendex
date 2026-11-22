# SPEC

## §G GOAL

measure 3 builds on same machine, same scripts, same seed (`.:V1`, D20, D32, D33); publish numbers & effort log.

## §N NAV

rel|path|lens
up|.|-
self|bench|k6 scripts, shared contract suite, seed data, results & effort log
sib|nix|flake, dev shell, pinned toolchains, local services (PostgreSQL, Mailpit, fake Google) via process-compose
sib|scripts|gate: `.pklith`, rendered `hk.pkl`, name guard, mirror-test checks, effort recorder
sib|fixtures|fake Google server (Rust) & forged JSON in `fixtures/google/`
sib|rails|rails build: Rails 8, Hotwire, Solid Queue
sib|phoenix|phoenix build: Phoenix LiveView, Ecto, Oban
sib|go|go build: chi, templ + htmx, pgx + sqlc, River

## §C CONSTRAINTS

- C1: k6 only; scripts read `TARGET` (base URL), ⊥ branch per build except `liveview_join.js` (Phoenix only).
- C2: `seed.sql` loads same data into any build DB (`.:V12`): 3 event types, weekly rules Mon–Fri 09:00–17:00 `Europe/Warsaw`, 200 bookings.
- C3: 1 build running at a time; others stopped; ≥ 5 runs per scenario; report median & spread (min, max).
- C4: result dir `results/<date>/` holds k6 JSON summaries, `machine.md` (model, OS, cores, RAM), `versions.md`, each build's server config.
- C5: p95 budget 200 ms (D20): peak = top rate w/ p95 ≤ 200, errors ≤ 1 %.

## §I INTERFACES

- file: `contract/*.js` HTTP contract suite (1 VU, every check ! pass).
- file: `slots.js`, `booking.js`, `race.js` (50 VUs, 1 slot), `liveview_join.js`, `load.js`.
- file: `seed.sql`, `run.sh <build>`, `stop.sh <build>`, `schema-check.sh` (`.:V12`), `results/config-<build>.md`, `effort.md`, `results/<date>/`.
- file: `bench.sh [--smoke] [runs]`, `connect-calendar.sh`, `fake-google.sh`.

## §V INVARIANTS

V1: contract suite green ∀ build before any load run.
V2: `race.js` → exactly 1 × 303 & 49 × 409 ∀ build.
V3: ∀ published number has date, machine & versions beside it.
V4: `tests.md` per build: examples, test:code LOC, suite time serial & parallel, coverage, gate time, mutation score, flaky reruns.

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M1 | contract suite | T1, T5 | suite runs; red against empty build |
| M5 | benchmark | T2, T3, T4, T6 | `results/<date>/` complete ∀ build |

id|status|task|cites
T1|x|contract suite from root §I|V1
T2|x|seed & run script|C2,C3
T3|x|load scenarios; smoke ∀ build|V2,C5
T4|.|results layout & publish; open until real run|V3
T5|~|contract: magic link from ∀ owner mail, ⊥ newest; contract week ⊥ `seed.sql` bookings|V1
T6|x|bench runs connect each build's calendar (fake OAuth) & fake Google at 50 ms ∴ `.:V5` HTTP cost counts|V3

## §B BUGS

id|date|cause|fix
B1|2026-11-22|contract took magic link from newest owner mail only; job-sent owner notice landed first ∴ check failed on Rails|V1
