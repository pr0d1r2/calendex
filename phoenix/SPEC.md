# SPEC

## §G GOAL

Phoenix LiveView build of root spec, copies `rails` product, nodes & gate (`.:C11`, D22).

## §F FEDERATION

dir|owns|⊥owns|tokens
lib|hub: 7 product nodes|build wiring (`phoenix` root)|-

## §N NAV

rel|path|lens
up|.|-
self|phoenix|phoenix build: Phoenix LiveView, Ecto, Oban
sib|nix|flake, dev shell, pinned toolchains, local services (PostgreSQL, Mailpit, fake Google) via process-compose
sib|scripts|gate: `.pklith`, rendered `hk.pkl`, name guard, mirror-test checks, effort recorder
sib|fixtures|fake Google server (Rust) & forged JSON in `fixtures/google/`
sib|bench|k6 scripts, shared contract suite, seed data, results & effort log
sib|rails|rails build: Rails 8, Hotwire, Solid Queue
sib|go|go build: chi, templ + htmx, pgx + sqlc, River

## §N NAV

rel|path|lens
up|.|-
self|phoenix|phoenix build: Phoenix LiveView, Ecto, Oban
sib|nix|flake, dev shell, pinned toolchains, local services (PostgreSQL, Mailpit, fake Google) via process-compose
sib|scripts|gate: `.pklith`, rendered `hk.pkl`, name guard, mirror-test checks, effort recorder
sib|fixtures|fake Google server (Rust) & forged JSON in `fixtures/google/`
sib|bench|k6 scripts, shared contract suite, seed data, results & effort log
sib|rails|rails build: Rails 8, Hotwire, Solid Queue
sib|go|go build: chi, templ + htmx, pgx + sqlc, River

## §C CONSTRAINTS

- C1: Elixir & OTP from nix (`nix` C1); deps via `deps_nix`.
- C2: 1 Mix app; node `lib/<node>/` holds `Calendex.<Node>` & its web modules; tests `test/<node>/`; Boundary per node, deps = hub §C graph.
- C3: slot page = LiveView; booking form posts over HTTP via `phx-trigger-action` ∴ `bench` POST same as other builds (`.:C4`).
- C4: Oban on same PostgreSQL; 1 queue per worker (custom Credo check).
- C5: gate = `rails` C5 rows mapped: `mix format`, `mix compile --warnings-as-errors`, Credo `--strict` + custom checks, Sobelow, `mix deps.audit`, `mix hex.audit`, licensir, Dialyzer, excellent_migrations, schema from empty = `mix ecto.dump`, Boundary, ExCoveralls 100% lines, mirror tests both ways, query budget via telemetry. gaps (no branch coverage, no database_consistency) → `bench/parity.md`.
- C6: tests: ExUnit, Ecto SQL Sandbox `async: true`, Req.Test | Bypass serving `fixtures/google` bytes, ExMachina factories.
- C7: serve on 3102 as `MIX_ENV=prod` release; tuning per `.:C8`.

## §I INTERFACES

- http: root `.:§I` on port 3102.
- file: build's own lockfile & migrations.

## §V INVARIANTS

V1: `bench/contract` green against this build (`.:V1`).
V2: ExCoveralls 100% lines; ratchet ⊥ falls.
V3: mirror test ∀ source file & ⊥ orphan test.
V4: ∀ node dep ∈ hub §C graph; violation refused by build's boundary tool.

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M4 | phoenix build | T1, T2 | ∀ hub node green; V1 green |

id|status|task|cites
T1|.|scaffold app & gate rows (C5)|V2,V3,V4
T2|.|waves: mail → auth → availability, calendar → slots → booking → reminder|V1

## §B BUGS

id|date|cause|fix
