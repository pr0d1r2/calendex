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
sib|analytics|side research: booking analytics in SQL, Go, PySpark, Spark Connect

## §C CONSTRAINTS

- C1: Go from nix (`nix` C1); module `calendex`, `go.sum` vendored via `buildGoModule` hash.
- C2: node = package tree `internal/<node>/`; `internal/app` wires nodes for both `cmd/`; go-arch-lint deps = hub §C graph.
- C3: chi router | Fiber v3 (fasthttp; ⊥ net/http adaptor), templ views + htmx, pgx pool, sqlc queries, goose migrations, River jobs (1 queue/job kind).
- C4: gate = `rails` C5 mapped: gofmt, vet, golangci-lint strict, govulncheck, go-licenses, go-arch-lint, `templ generate`, `sqlc diff` clean, schema golden (`pg_dump --schema-only` from empty), `go test -race` 100% stmts, mirror `x_test.go`, pgx query budget; ⊥ branch cov → `bench/parity.md`.
- C5: tests: `go test`, template DB clone/package, `httptest` | real fake Google, `fixtures/google`.
- C6: serve chi on 3103, Fiber on 3104; release build, `GOMAXPROCS` = cores (`.:C8`); Fiber prefork off (`internal/web/README.md`).
- C7: nodes ⊥ import chi | Fiber; neutral handlers & routes (`internal/web`) mounted by `cmd/calendex` | `internal/web/fiberweb`.

## §I INTERFACES

- http: root `.:§I` on 3103 (chi) & 3104 (Fiber).
- file: build's own lockfile & migrations.

## §V INVARIANTS

V1: `bench/contract` green on both stacks (`.:V1`).
V2: statement coverage 100%; ratchet ⊥ falls.
V3: mirror test ∀ source file & ⊥ orphan test.
V4: ∀ node dep ∈ hub §C graph, else go-arch-lint refuses.
V5: ∀ route: chi & Fiber same status, Location, Content-Type & body; test replays 1 script on both.
V6: request bounds equal ∀ stack (`web` limits): read 5 s, write 30 s, idle 60 s, body 4 MiB → 413 before the gate.

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M4 | go build | T1, T2 | ∀ hub node green; V1 green |
| M6 | Fiber stack | T3 | V1, V5 green on go-fiber |
| M7 | `.:M7` | T4 | owner |

id|status|task|cites
T1|x|scaffold app & gate rows (C5)|V2,V3,V4
T2|x|waves in hub §C order|V1
T3|x|Fiber stack (owner, 2026-11-22)|C7,V1,V5
T4|.|htmx loaded, unused|C3

## §B BUGS

id|date|cause|fix
B1|2026-11-29|no key → random key, even prod|`CALENDEX_ENV=production` refuses
B2|2026-11-29|`CALENDEX_ENV` typo → dev; short key ok (review)|unknown env & key < 32 B refused
B3|2026-11-29|chi ⊥ timeouts & body cap, `/static/` listed (review)|V5,V6
