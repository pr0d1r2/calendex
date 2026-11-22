# Tooling parity

One row per check or test technique any build has (root V17, C12): per
build `ported` with the tool, or `gap` with a candidate tool (an existing
one, or a new-tool idea). Gate row ids are the `.pklith` ids. Other cell
words: `equivalent` (a different tool with the same intent), `partial`
(part of the intent), `n/a` (the build has nothing the technique applies
to, with the reason).

Filled for every build after the wave-14 bench (bench:T12, T15). Rows
marked † come from `bench/learnings.md`: test and check techniques one
build's waves used that another lacks.

## Gate checks

| check / technique | rails | phoenix | go | note |
|---|---|---|---|---|
| style lint, every rule on | ported: rubocop, all cops + plugins | ported: `credo --strict`, every opt-in check on | ported: golangci-lint, `default: all`, 8 off each with its reason in `go/.golangci.yml` | phoenix turns off no check; Specs skips mix.exs and migrations, ModuleDependencies skips the three shell modules, each with its reason in `.credo.exs`; go: go also has `gofmt` and `go vet` rows, as C4 names them |
| formatter | ported: rubocop layout cops | ported: `mix format --check-formatted` + HTMLFormatter for HEEx | ported: gofmt, gofumpt, goimports | phoenix: `mix format` inputs miss `priv/repo/seeds.exs` (learnings, open) |
| code smells | ported: reek | ported: credo design and refactor checks | equivalent: golangci-lint's gocritic, revive, unparam, nestif, ireturn and the rest of the all set | credo has no reek-style feature-envy or data-clump detectors; candidate: new credo plugin; go: no Go tool names smells as reek does; covered by linter rules, not one smell catalogue |
| complexity score per method | ported: flog (`rake gate:flog`) | ported: credo `ABCSize` (max 30) | equivalent: golangci-lint gocognit (≥ 20 refused), cyclop (10), funlen (40 lines, 30 statements) | different metrics: flog weighs calls, ABCSize counts assignments, branches, conditions, gocognit weighs nesting |
| structural duplication | ported: flay (`rake gate:flay`) | ported: credo `DuplicatedCode` (mass 25) | equivalent: golangci-lint dupl, 100 tokens | go: token threshold, not AST mass |
| dependencies per module † | gap; candidate: custom rubocop cop counting constants a class references | ported: credo `ModuleDependencies` (max 10) | gap; candidate: new linter counting imported packages and called package-level symbols per file | phoenix: the cap forced facade + internals shapes (learnings) |
| template lint | ported: erb_lint | gap: no HEEx linter; HTMLFormatter and LiveView's compile-time template checks only | gap: no templ linter (a11y, attribute rules); `templ fmt` and `templ generate` diffs only | candidates: a HEEx linter as a credo plugin over `Phoenix.LiveView.Tokenizer`; templ lint rules upstream |
| security scan | ported: brakeman | ported: sobelow (`.sobelow-conf`, Config.HTTPS accepted: local only) | equivalent: gosec inside golangci-lint (all rules) | go: no separate row; findings fail golangci-lint |
| boundary calls checked | ported: `packwerk check` | ported: Boundary compiler, `--warnings-as-errors` | ported: go-arch-lint check, edges = go/internal C1 | Boundary checks calls and macro uses, not alias references (off by default); go: one row does both; go: external test packages need a self edge (`db`) |
| node graph = spec graph | gap: package.yml read by hand against the hub C1 | ported: each node's test parses `phoenix/lib/SPEC.md` C1 and compares Boundary deps | gap: `.go-arch-lint.yml` read by hand against `go/internal/SPEC.md` C1 | candidate for rails and go: a test per node reading the hub's C1, as phoenix's `HubGraph` |
| routes = hub graph † | gap | gap | gap | router → node handler refs are runtime dispatch; packwerk, Boundary and go-arch-lint are all blind to them; candidate: new route-table check against the hub graph |
| YAML lint | ported: yamllint | n/a: no YAML in phoenix | ported: `go-yamllint` row on `go/**/*.yml, *.yaml` |  |
| dependency CVEs | ported: bundler-audit | ported: `mix deps.audit` (mix_audit) | ported: govulncheck (JSON filtered by `govulncheck.ignore`), `go mod tidy -diff`, `go mod verify` | go: GO-2026-6859 (stdlib, go1.26.10) accepted until nixpkgs ships go1.26.11; govulncheck has no ignore file, so the row filters its JSON with jq |
| retired dependencies | gap | ported: `mix hex.audit` | gap: retracted module versions unchecked | candidates: rails: `gem yank` status check, new-tool idea; go: a row failing on `go list -m -retracted -u all` output |
| licence allow-list | ported: `rake gate:licenses` | ported: `mix gate.licenses` (own Mix task) | ported: go-licenses check, allow-list in the row | licensir (phoenix C5) crashes on Elixir 1.19: `Mix.Dep.loaded/1` is gone; upstream ask to file; go: own packages ignored: no LICENSE file yet (root C13) |
| schema from empty | ported: `db/schema.rb` diff | ported: `priv/repo/structure.sql` diff via `mix ecto.dump` | ported: goose up on empty DB, `pg_dump --schema-only` = `go/db/schema.sql` | pg_dump 18 writes random `\restrict` keys; phoenix's `ecto.dump` alias drops them; go: `--restrict-key` pins pg_dump 18's random `\restrict` line; final blank line dropped, which the hygiene fixer strips |
| product schema equal across builds | ported: `bench/schema-check.sh` (root V12) | ported: same script | ported: same script | not a gate row (migrates all three, about 3 minutes); the `bench-seed` row checks the seed against goose's shape |
| models vs schema | ported: database_consistency | gap | partial: `sqlc diff` (queries type-check against migrations, generated code current) | candidate for phoenix: new tool comparing Ecto schemas with the database (nullability, lengths, unique indexes vs validations); go: no check of constraints vs code; candidate: `sqlc vet` rules |
| migration safety | gap | ported: excellent_migrations | gap | candidates: rails: strong_migrations; go: squawk (lints plain PostgreSQL migration SQL) |
| production loads without dev gems | ported: eager-load row | ported: `MIX_ENV=prod mix compile --warnings-as-errors` | equivalent: `go build -trimpath` of `cmd/calendex` (go-build row) | go: Go compiles every package; no lazy loading to catch |
| compiler warnings are errors | gap: Ruby has no compile step; `ruby -w` unchecked | ported: `mix compile --force --warnings-as-errors` | equivalent: the Go compiler refuses unused imports and variables; `go vet` row for the rest | candidate for rails: run specs with `RUBYOPT=-W:deprecated` and fail on output |
| static type analysis | gap | ported: Dialyzer (`mix dialyzer`, flags error_handling, extra_return, missing_return, underspecs) | ported: Go's static types (go-build, go-vet) | candidate for rails: sorbet or steep |
| compile-time query check | gap; candidate: none in ActiveRecord | gap: Ecto checks query syntax at compile time, not columns against the database | ported: sqlc type-checks each query against the migrations (sqlc-diff) | candidate for phoenix: a test that runs `EXPLAIN` on every `Repo` query in the suite |
| vendored lockfile in nix | gap (TODO gemset-nix): gemset.nix needs bundix in the flake | gap (TODO deps-nix): deps_nix not wired into the flake | gap (TODO go-vendor-hash): no flake package of the app for buildGoModule's vendorHash | all three wait for a flake package of the app (nix node) |
| vendored third-party file hash | n/a: no vendored third-party file (importmap pins only) | n/a: no vendored third-party file | gap: htmx 2.0.4 sha256 checked by hand against the README beside it | candidate: a gate row rehashing vendored files against a committed list |
| one queue per job | gap (TODO job-queue-cop): custom cop not written; jobs exist since wave-6 | gap (TODO job-queue-check): custom Credo check not written; workers exist since wave-12 | gap (TODO go-job-queue): no check over the workers main registers; jobs exist since wave-12 | the TODOs say "no job exists yet"; stale since the booking waves |
| JS lint and mirror | gap (TODO): no Node build | gap (TODO): no Node build | n/a: no own JS; htmx 2.0.4 vendored at `go/internal/web/static/` | go: minified htmx skipped by typos (`.typos.toml`) |
| web framework imports confined to the shell † | n/a: one web stack, Rails is the app | n/a: one web stack, Phoenix is the app | ported: go-arch-lint vendor rules, chi only in `web`, Fiber only in `fiberweb` | go: wave-19; go-arch-lint's deepScan reads a node's value passed to a shell function as a forbidden edge, worked around with an interface-typed variable; upstream ask to file |

## Test techniques

| check / technique | rails | phoenix | go | note |
|---|---|---|---|---|
| tests | ported: RSpec + parallel_tests (DB per worker) | ported: ExUnit, Ecto SQL Sandbox `async: true` | ported: `go test -race`, 100% statements of hand-written code | counts, LOC ratio and suite times: `bench/results/<date>/tests.md` |
| line coverage 100% | ported: SimpleCov | ported: ExCoveralls | ported: statements 100% of hand-written code (go-test row; generated files filtered out) | go statements ≈ lines |
| branch coverage 100% | ported: SimpleCov | gap | gap | the Erlang cover tool counts lines only; candidate: new tool, branch counters via a compiler tracer; go: candidate: gobco |
| method coverage 100% | ported: SimpleCov | gap | partial: `go tool cover -func` lists every function, 100% total implies each is entered | phoenix: candidate: derive per-function coverage from cover's line data |
| coverage ratchet | ported: `.simplecov_baseline.yml` | ported: 100% floor in `coveralls.json` | gap: total 100% leaves no floor to ratchet | at 100% the floor is the ratchet; go: candidate: a per-file floor file read from `go tool cover -func` once below 100% is allowed |
| view coverage | ported: `cover_views`, ERB measured by every spec (rails T3) | ported: templates are `~H` in `.ex` files, so line coverage reaches them | partial: `.templ` reached through generated `_templ.go` statements, which the coverage filter drops as generated | go: candidate: templ coverage of `.templ` lines |
| template compiled once per process † | ported: `spec/support/template_compiles.rb` raises on a second compile (coverage reset, B4 follow-up) | n/a: `~H` compiled with the module, once | n/a: templ generates Go at build time | the recompile reset coverage by spec order (16.67% in one merge) |
| mutation score | gap | gap | gap | no tool wired in any build; candidates: mutant (rails), muzak or exavier (phoenix), gremlins or go-mutesting (go) |
| mirror tests both ways | ported: exists/orphan rule pairs per pack, views included | ported: one exists/orphan pair, nodes included | ported: `go-test-exists`/`go-test-orphan`, `go-templ-test`/`go-templ-orphan` | go: doc.go, `_templ.go`, sqlc `queries/*.go` exempt |
| shared test helpers have a home † | ported: `spec/support/` | ported: `test/support/` exempt from the orphan rule | gap: the mirror rule leaves no `testhelpers_test.go`; helpers repeat per package | candidate: exempt `internal/testsupport/` (or `*_helpers_test.go`) from go-test-orphan |
| example reaches its body | gap: paradigm RUBY.md names the guard; not wired in `rails/spec` | gap | gap | candidates: rails: the paradigm guard; phoenix: ExUnit formatter counting assertions per test; go: `go test -json` check that no test ends with zero assertions |
| DB per test worker | ported: parallel_tests, `TEST_ENV_NUMBER` | equivalent: one test DB, one sandboxed transaction per async test | ported: `internal/testdb`, template DB cloned per test package | template rebuilt when the migrations' digest changes; phoenix's sandbox exposes cross-test exclusion blocking that per-worker DBs hide (learnings) |
| query budget per test | gap (TODO query-budget) | gap (TODO query-budget): Ecto telemetry | ported: pgx tracer counts queries per pool (`testdb.Pool`); `/up` held to 1 | go: budget asserted in each test, no separate row |
| N+1 refusal | ported: `strict_loading_by_default` | equivalent: Ecto never lazy-loads, an unloaded association raises | equivalent: no ORM; sqlc queries are explicit, the query budget catches a loop | a query budget would still catch an explicit loop in phoenix |
| race detector in tests | gap; candidate: none for MRI (GVL) | n/a: BEAM processes share no memory | ported: `go test -race` | DB races: next row |
| 50-way booking race over real HTTP † | ported: `bench/race.js` via `bench/run-race.sh` | ported: same script | ported: same script | in-process races serialise on the pool and hide `40P01` (B7); needs ≥ 2 server processes (learnings) |
| real `40P01` reproduced in a test † | ported: two transactions each insert over the other's uncommitted row (booking spec) | partial: the retry tested with a forged `deadlock_detected` error (`commit_test.exs`) | partial: own in-process race caught a deadlock pre-commit; retry tested through it | candidate: port the rails two-transaction spec |
| external HTTP stubs from forged JSON | ported: WebMock serving `fixtures/google` | ported: Bypass serving `fixtures/google` bytes (`test/support/google.ex`), real socket per test | ported: `httptest` servers serving `fixtures/google` bytes per node | rails: WebMock skips the transport; a stub hid calendar B1 (`net/http` never required) |
| smoke test against the running fake Google † | gap: WebMock only | gap: Bypass only | ported: smoke tests in the normal suite fail (not skip) when the fake is down | candidate: one tagged spec per build hitting `localhost:3110` |
| shared executable fixtures † | ported: `fixtures/slots` (31 cases), `fixtures/questions` (keys, transliteration) | ported: same files | ported: same files (gate-checked embedded copy of the letter table) | changing a shared fixture triggers every build's test row (gate globs) |
| real SMTP in tests † | partial: delivery over SMTP to Mailpit checked in `application_mailer_spec`; others use the `:test` method | ported: round trip read back through the Mailpit API | equivalent: own fake SMTP server reading the wire bytes | go needed ~150 lines for its fake SMTP server (learnings) |
| SMTP failure paths † | gap | gap | ported: fake SMTP refuses each step (greeting, AUTH, MAIL, RCPT, DATA, end) | candidate: a refusing SMTP stub per build |
| wire bytes parsed in mail tests † | gap: specs inspect mail objects before encoding | partial: Mailpit API returns the parsed message | ported: standard MIME parsers over the bytes sent | |
| time passed as an argument † | gap: time travel helpers | ported: `now` argument (`Ics.build/4`) | ported: `now` passed as an argument (e.g. `calendar.expiresAt`) | rails: 17 spec files use `travel_to`/`freeze_time` |
| job args serialised in tests † | gap: `perform_now` skips serialisation | ported: Oban helpers JSON-round-trip args before `perform_job` | ported: River args are JSON-encoded on insert in tests | candidate for rails: assert `ActiveJob` round-trips args in a shared example |
| scheduled job run against the queue tables † | gap: test adapter never touches Solid Queue tables | partial: `perform_job` runs the worker, not the queue | ported: River `Subscribe(EventKindJobCompleted)` runs a real job against the DB | |
| DB checks proven by bypassing validation † | equivalent: database_consistency compares validations with constraints | gap | ported: tests insert invalid rows directly and expect the constraint to refuse | |
| cross-origin POST refused (Fetch metadata) † | gap | gap | ported: `http.CrossOriginProtection` | candidates: a Rack middleware, a Plug checking `Sec-Fetch-Site` |
| owner guard cannot be forgotten † | ported: inherited from `Auth::AdminController` | gap: each module must remember `plug`/`on_mount`; candidate: custom Credo check "every /admin module uses RequireOwner" | ported: guard on the whole `/admin` prefix | |
| one request script replayed on two web stacks † | n/a: one web stack | n/a: one web stack | ported: `cmd/calendex-fiber` parity test, 83 steps, chi vs Fiber byte for byte (go V5) | go: wave-19 |

## Open gaps per build (root C17)

Counted mechanically: cells that start with `gap` (each `gap (TODO …)` is
open). `partial`, `equivalent` and `n/a` are not counted. 58 rows above
(28 gate checks, 30 test techniques).

| build | open gaps | partial |
|---|---|---|
| rails | 22 | 1 |
| phoenix | 17 | 3 |
| go | 14 | 4 |
| go-fiber | 15 | 4 |

The count leans against Rails by construction: Rails was built first
(D34), so most † rows are techniques the later builds found and Rails
lacks; the rows Phoenix and Go copied from Rails were ported or recorded
as gaps during their own waves. 5 gaps are shared by all three (routes =
hub graph, vendored lockfile in nix, one queue per job, mutation score,
example reaches its body).

## go-fiber (wave-19)

The Fiber stack (root C1, owner 2026-11-22) is the same Go module as
`go`: every gate row in the go column (gofmt, go vet, golangci-lint,
go-arch-lint, sqlc, templ, govulncheck, go-licenses, go-build, `go test
-race` at 100% statements, mirror tests) runs over its code too, and
every test technique the go column ports holds for it, through the
shared nodes. So go-fiber's count is go's 14, plus one gap of its own
(C12):

| check / technique | go-fiber | note |
|---|---|---|
| pooled request context not kept past the handler | gap; candidate: new go/analysis pass flagging a `fiber.Ctx`, or a string or slice read from it, that escapes the handler (stored, sent to a goroutine) | fasthttp reuses the ctx and its buffers once the handler returns; `fiberweb` copies every string it hands out, by hand; golangci-lint has no Fiber rule, chi needs none |

Test helpers: no gap. Fiber's `app.Test` drives an app with net/http's
request and response types (in-memory, no socket), as `httptest` does for
chi; the parity test serves both on real sockets.
