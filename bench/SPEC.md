# SPEC

## §G GOAL

measure ∀ build: same machine, scripts, seed (`.:V1`, D20, D32, D33); publish numbers, effort log.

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
sib|corpus|feature corpus ∀ build
sib|analytics|side research: booking analytics in SQL, Go, PySpark, Spark Connect

## §C CONSTRAINTS

- C1: k6 only; scripts read `TARGET`, ⊥ branch per build except `liveview_join.js`.
- C2: `seed.sql`: same data ∀ build DB (`.:V12`); contents `README.md`.
- C3: 1 build running; ≥ 5 runs/scenario; median (min–max).
- C4: `results/<date>/`: k6 JSON, machine, versions, server configs.
- C5: p95 budget 200 ms (D20): peak = top step w/ p95 ≤ 200, errors ≤ 1 % (non-200 \| `#google-notice`), ≥ 95 % delivered, else fail.
- C6: slot ladder 25–6400 /s ×2 (owner 2026-11-22); peak at top step = lower bound; per step: k6, fake, server & foreign CPU, fake TIME_WAIT.
- C7: fake 50 ms decides (`.:C17`); 0 ms supplementary, iff fake alone ⊥ limit.

## §I INTERFACES

- file: `contract/*.js` HTTP contract suite (1 VU, ∀ check ! pass).
- file: k6 `*.js`, `seed.sql`, `effort.md`, `results/<date>/`, `*.sh`; usage & env `README.md`.

## §V INVARIANTS

V1: contract suite green ∀ build before any load run.
V2: `race.js` → exactly 1 × 303 & 49 × 409 ∀ build.
V3: ∀ published number: date, machine, versions beside.
V4: `tests.md` per build, columns `README.md` (`.:V16`).
V5: ⊥ stray process: stop kills server's group; interrupt stops k6, build, fake; smoke deletes only `results/smoke`.
V6: run starts w/ ⊥ leftover job, seed's Warsaw week.

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M1 | contract suite | T1, T5 | suite runs; red on empty build |
| M5 | benchmark | T2, T3, T4, T6, T7, T8 | `results/<date>/` complete ∀ build |

id|status|task|cites
T1|x|contract suite from root §I|V1
T2|x|seed & run script|C2,C3
T3|x|load scenarios, smoke ∀ build|V2,C5
T4|x|results layout & publish|V3
T5|x|contract robustness (B1)|V1
T6|x|calendar connected, fake 50 ms (`.:V5`)|V3
T7|x|memory = footprint, ⊥ RSS sum|V3
T8|x|ceiling: ladder, 0 ms mode, rerun|C5,C6,C7

## §B BUGS

id|date|cause|fix
B1|2026-11-22|contract took newest owner mail, a notice ∴ Rails red|V1
B2|2026-11-22|contract took connect's spent owner link ∴ Go red|V1
B3|2026-11-29|bats ps stub clock ≠ sample's|C6
B4|2026-11-29|status-only check passed degraded pages|C5
B5|2026-11-29|power sampled at run end only|V3
B6|2026-11-29|`nix-*` tools classed desktop|C6
B7|2026-11-29|summary header from env, ⊥ rows ∴ wrong ref rate|V3
B8|2026-11-29|smoke deleted any `BENCH_OUT`; interrupt left k6 running|V5
B9|2026-11-29|notice jobs retried into next run|V6
B10|2026-11-29|stop signalled pid only ∴ Puma workers outlived it|V5
B11|2026-11-29|k6, puma classed bench by name ∴ orphans too|C6
B12|2026-11-29|`schema-check.sh` w/ 1 build passed|`.:V12`
B13|2026-11-29|`load.js` peak rule untested|C5
B14|2026-11-29|week rolls Mon 00:00 ∴ contract week ≠ seed's|V6
