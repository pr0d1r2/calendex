# SPEC

## §G GOAL

Go build of root spec, copies `rails` product, nodes & gate (`.:C11`, D26); 2 web stacks, 1 core (`.:C1`).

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
sib|corpus|feature corpus ∀ build

## §C CONSTRAINTS

- C1: Go from nix (`nix` C1); module `calendex`, `go.sum` vendored via `buildGoModule` hash.
- C2: node = package tree `internal/<node>/`; `internal/app` wires nodes for both `cmd/`; go-arch-lint deps = hub §C graph.
- C3: chi router | Fiber v3 (fasthttp; ⊥ net/http adaptor), templ views + htmx, pgx pool, sqlc queries, goose migrations, River jobs (1 queue per job kind).
- C4: gate = `rails` C5 rows mapped: gofmt, `go vet`, golangci-lint (strict set), govulncheck, go-licenses, go-arch-lint, `templ generate` & `sqlc diff` clean, schema from empty = `pg_dump --schema-only` golden, `go test -race` 100% statements, mirror `x.go` ↔ `x_test.go`, query budget via pgx tracer. gaps (no branch coverage) → `bench/parity.md`.
- C5: tests: `go test`, template DB cloned per package, `httptest` | real fake Google, fixtures from `fixtures/google`.
- C6: serve chi on 3103, Fiber on 3104; release build, `GOMAXPROCS` = cores (`.:C8`); Fiber prefork off (why: `internal/web/README.md`).
- C7: nodes ⊥ import chi | Fiber: handlers & routes transport-neutral (`internal/web`), mounted on chi (`cmd/calendex`) | Fiber (`internal/web/fiberweb`, `cmd/calendex-fiber`).

## §I INTERFACES

- http: root `.:§I` on 3103 (chi) & 3104 (Fiber).
- file: build's own lockfile & migrations.

## §V INVARIANTS

V1: `bench/contract` green against both stacks (`.:V1`).
V2: statement coverage 100%; ratchet ⊥ falls.
V3: mirror test ∀ source file & ⊥ orphan test.
V4: ∀ node dep ∈ hub §C graph; violation refused by build's boundary tool.
V5: ∀ route: chi & Fiber same status, Location, Content-Type & body; test replays 1 script on both.

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M4 | go build | T1, T2 | ∀ hub node green; V1 green |
| M6 | Fiber stack | T3 | V1, V5 green on go-fiber |

id|status|task|cites
T1|x|scaffold app & gate rows (C5)|V2,V3,V4
T2|x|waves: mail → auth → availability, calendar → slots → booking → reminder|V1
T3|x|Fiber stack (owner, 2026-11-22)|C7,V1,V5

## §B BUGS

id|date|cause|fix
