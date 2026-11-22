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

- C1: k6 only; scripts read `TARGET`, ⊥ branch per build except `liveview_join.js` (Phoenix).
- C2: `seed.sql` loads same data into any build DB (`.:V12`); contents `README.md`.
- C3: 1 build running; ≥ 5 runs per scenario; median (min–max).
- C4: `results/<date>/`: k6 JSON, `machine.md`, `versions.md`, server configs.
- C5: p95 budget 200 ms (D20): peak = top step w/ p95 ≤ 200, errors ≤ 1 %, ≥ 95 % delivered, else fail.
- C6: slot ladder 25–1600, 3200, 6400 /s (owner 2026-11-22); peak at top step = lower bound; k6, fake, server CPU per step.
- C7: fake 50 ms decides (`.:C17`); 0 ms supplementary, iff fake alone ⊥ limit (`fake_google.js`).

## §I INTERFACES

- file: `contract/*.js` HTTP contract suite (1 VU, every check ! pass).
- file: k6 `slots.js`, `booking.js`, `race.js`, `liveview_join.js`, `fake_google.js`, `load.js`.
- file: `seed.sql`, `effort.md`, `results/<date>/`; `bench.sh`, `run.sh`, `stop.sh`, `schema-check.sh` (`.:V12`), `connect-calendar.sh`, `fake-google.sh`: usage & env `README.md`.

## §V INVARIANTS

V1: contract suite green ∀ build before any load run.
V2: `race.js` → exactly 1 × 303 & 49 × 409 ∀ build.
V3: ∀ published number: date, machine, versions beside.
V4: `tests.md` per build, columns `README.md` (`.:V16`).

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M1 | contract suite | T1, T5 | suite runs; red on empty build |
| M5 | benchmark | T2, T3, T4, T6, T7, T8 | `results/<date>/` complete ∀ build |

id|status|task|cites
T1|x|contract suite from root §I|V1
T2|x|seed & run script|C2,C3
T3|x|load scenarios; smoke ∀ build|V2,C5
T4|x|results layout & publish|V3
T5|x|contract robustness (B1)|V1
T6|x|calendar connected, fake 50 ms (`.:V5`)|V3
T7|x|memory = physical footprint, ⊥ RSS sum|V3
T8|.|ceiling: ladder, 0 ms, headroom, rerun|C5,C6,C7

## §B BUGS

id|date|cause|fix
B1|2026-11-22|contract read newest owner mail only; owner notice landed first ∴ Rails check failed|V1
