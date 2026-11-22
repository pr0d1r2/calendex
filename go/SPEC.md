# SPEC

## §G GOAL

Go build of root spec, copies `rails` product, nodes & gate (`.:C11`, D26).

## §F FEDERATION

dir|owns|⊥owns|tokens
internal|hub: 7 product nodes|build wiring (`go` root)|-

## §N NAV

rel|path|lens
up|.|-
self|go|go build: chi, templ + htmx, pgx + sqlc, River
sib|nix|flake, dev shell, pinned toolchains, local services (PostgreSQL, Mailpit, fake Google) via process-compose
sib|scripts|gate: `.pklith`, rendered `hk.pkl`, name guard, mirror-test checks, effort recorder
sib|fixtures|fake Google server (Rust) & forged JSON in `fixtures/google/`
sib|bench|k6 scripts, shared contract suite, seed data, results & effort log
sib|rails|rails build: Rails 8, Hotwire, Solid Queue
sib|phoenix|phoenix build: Phoenix LiveView, Ecto, Oban

## §N NAV

rel|path|lens
up|.|-
self|go|go build: chi, templ + htmx, pgx + sqlc, River
sib|nix|flake, dev shell, pinned toolchains, local services (PostgreSQL, Mailpit, fake Google) via process-compose
sib|scripts|gate: `.pklith`, rendered `hk.pkl`, name guard, mirror-test checks, effort recorder
sib|fixtures|fake Google server (Rust) & forged JSON in `fixtures/google/`
sib|bench|k6 scripts, shared contract suite, seed data, results & effort log
sib|rails|rails build: Rails 8, Hotwire, Solid Queue
sib|phoenix|phoenix build: Phoenix LiveView, Ecto, Oban

## §C CONSTRAINTS

- C1: Go from nix (`nix` C1); module `calendex`, `go.sum` vendored via `buildGoModule` hash.
- C2: node = package tree `internal/<node>/`; `cmd/calendex` wires nodes; go-arch-lint deps = hub §C graph.
- C3: chi router, templ views + htmx, pgx pool, sqlc queries, goose migrations, River jobs (1 queue per job kind).
- C4: gate = `rails` C5 rows mapped: gofmt, `go vet`, golangci-lint (strict set), govulncheck, go-licenses, go-arch-lint, `templ generate` & `sqlc diff` clean, schema from empty = `pg_dump --schema-only` golden, `go test -race` 100% statements, mirror `x.go` ↔ `x_test.go`, query budget via pgx tracer. gaps (no branch coverage) → `bench/parity.md`.
- C5: tests: `go test`, template DB cloned per package, `httptest` | real fake Google, fixtures from `fixtures/google`.
- C6: serve on 3103, release build, `GOMAXPROCS` = cores (`.:C8`).

## §I INTERFACES

- http: root `.:§I` on port 3103.
- file: build's own lockfile & migrations.

## §V INVARIANTS

V1: `bench/contract` green against this build (`.:V1`).
V2: statement coverage 100%; ratchet ⊥ falls.
V3: mirror test ∀ source file & ⊥ orphan test.
V4: ∀ node dep ∈ hub §C graph; violation refused by build's boundary tool.

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M4 | go build | T1, T2 | ∀ hub node green; V1 green |

id|status|task|cites
T1|.|scaffold app & gate rows (C5)|V2,V3,V4
T2|.|waves: mail → auth → availability, calendar → slots → booking → reminder|V1

## §B BUGS

id|date|cause|fix
