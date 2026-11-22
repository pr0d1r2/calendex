# Tooling parity

One row per check or test technique any build has (root V17, C12): per
build `ported` with the tool, or `gap` with a candidate tool (an existing
one, or a new-tool idea). Gate row ids are the `.pklith` ids. `-` = that
build has not filled its column yet.

| check / technique | rails | phoenix | go | note |
|---|---|---|---|---|
| style lint, every rule on | ported: rubocop, all cops + plugins | ported: `credo --strict`, every opt-in check on | ported: golangci-lint, `default: all`, 8 off each with its reason in `go/.golangci.yml` | phoenix turns off no check; Specs skips mix.exs and migrations, ModuleDependencies skips the three shell modules, each with its reason in `.credo.exs`; go: go also has `gofmt` and `go vet` rows, as C4 names them |
| formatter | ported: rubocop layout cops | ported: `mix format --check-formatted` + HTMLFormatter for HEEx | ported: gofmt, gofumpt, goimports |  |
| code smells | ported: reek | ported: credo design and refactor checks | equivalent: golangci-lint's gocritic, revive, unparam, nestif, ireturn and the rest of the all set | credo has no reek-style feature-envy or data-clump detectors; candidate: new credo plugin; go: no Go tool names smells as reek does; covered by linter rules, not one smell catalogue |
| complexity score per method | ported: flog (`rake gate:flog`) | ported: credo `ABCSize` (max 30) | - | different metric: flog weighs calls, ABCSize counts assignments, branches, conditions |
| structural duplication | ported: flay (`rake gate:flay`) | ported: credo `DuplicatedCode` (mass 25) | equivalent: golangci-lint dupl, 100 tokens | go: token threshold, not AST mass |
| template lint | ported: erb_lint | gap: no HEEx linter; HTMLFormatter and LiveView's compile-time template checks only | - | candidate: new tool, a HEEx linter as a credo plugin over `Phoenix.LiveView.Tokenizer` |
| security scan | ported: brakeman | ported: sobelow (`.sobelow-conf`, Config.HTTPS accepted: local only) | equivalent: gosec inside golangci-lint (all rules) | go: no separate row; findings fail golangci-lint |
| boundary calls checked | ported: `packwerk check` | ported: Boundary compiler, `--warnings-as-errors` | ported: go-arch-lint check, edges = go/internal C1 | Boundary checks calls and macro uses, not alias references (off by default); go: one row does both; go: external test packages need a self edge (`db`) |
| boundary calls checked | ported: `packwerk check` | ported: Boundary compiler, `--warnings-as-errors` | ported: go-arch-lint check, edges = go/internal C1 | Boundary checks calls and macro uses, not alias references (off by default); go: one row does both; go: external test packages need a self edge (`db`) |
| node graph = spec graph | gap: package.yml read by hand against the hub C1 | ported: each node's test parses `phoenix/lib/SPEC.md` C1 and compares Boundary deps | - | candidate for rails: a spec per package.yml reading `rails/packs/SPEC.md` |
| YAML lint | ported: yamllint | n/a: no YAML in phoenix | ported: `go-yamllint` row on `go/**/*.yml, *.yaml` |  |
| dependency CVEs | ported: bundler-audit | ported: `mix deps.audit` (mix_audit) | ported: `go mod tidy -diff`, `go mod verify` | go: GO-2026-6859 (stdlib, go1.26.10) accepted until nixpkgs ships go1.26.11; govulncheck has no ignore file, so the row filters its JSON with jq |
| retired dependencies | gap | ported: `mix hex.audit` | - | candidate for rails: `gem yank` status check, new-tool idea |
| licence allow-list | ported: `rake gate:licenses` | ported: `mix gate.licenses` (own Mix task) | ported: go-licenses check, allow-list in the row | licensir (phoenix C5) crashes on Elixir 1.19: `Mix.Dep.loaded/1` is gone; upstream ask to file; go: own packages ignored: no LICENSE file yet (root C13) |
| schema from empty | ported: `db/schema.rb` diff | ported: `priv/repo/structure.sql` diff via `mix ecto.dump` | ported: goose up on empty DB, `pg_dump --schema-only` = `go/db/schema.sql` | pg_dump 18 writes random `\restrict` keys; phoenix's `ecto.dump` alias drops them; go: `--restrict-key` pins pg_dump 18's random `\restrict` line; final blank line dropped, which the hygiene fixer strips |
| models vs schema | ported: database_consistency | gap | partial: `sqlc diff` (queries type-check against migrations, generated code current) | candidate: new tool comparing Ecto schemas with the database (nullability, lengths, unique indexes vs validations); go: gap: no check of constraints vs code; candidate: `sqlc vet` rules |
| migration safety | gap | ported: excellent_migrations | - | candidate for rails: strong_migrations |
| production loads without dev gems | ported: eager-load row | ported: `MIX_ENV=prod mix compile --warnings-as-errors` | equivalent: `go build -trimpath` of `cmd/calendex` | go: Go compiles every package; no lazy loading to catch |
| compiler warnings are errors | gap: Ruby has no compile step; `ruby -w` unchecked | ported: `mix compile --force --warnings-as-errors` | - | candidate for rails: run specs with `RUBYOPT=-W:deprecated` and fail on output |
| static type analysis | gap | ported: Dialyzer (`mix dialyzer`, flags error_handling, extra_return, missing_return, underspecs) | - | candidate for rails: sorbet or steep |
| tests | ported: RSpec + parallel_tests (DB per worker) | ported: ExUnit, Ecto SQL Sandbox `async: true` | ported: `go test -race`, 100% statements of hand-written code | go: gap: no branch or method coverage in Go (statements only); candidate: gobco (branch coverage) |
| line coverage 100% | ported: SimpleCov | ported: ExCoveralls | - |  |
| branch coverage 100% | ported: SimpleCov | gap | - | the Erlang cover tool counts lines only; candidate: new tool, branch counters via a compiler tracer |
| method coverage 100% | ported: SimpleCov | gap | equivalent: golangci-lint gocognit ≥ 20, cyclop 10, funlen 40 lines | same cause; candidate: derive per-function coverage from cover's line data; go: cognitive complexity is not flog's ABC score; thresholds chosen to match intent |
| coverage ratchet | ported: `.simplecov_baseline.yml` | ported: 100% floor in `coveralls.json` | gap: total 100% leaves no floor to ratchet | at 100% the floor is the ratchet; go: candidate: a per-file floor file read from `go tool cover -func` once below 100% is allowed |
| view coverage | gap: rails T3 (`cover_views`) | ported: templates are `~H` in `.ex` files, so line coverage reaches them | partial: `templ fmt` diff + `templ generate` diff rows | go: gap: no templ linter (a11y, attribute rules); candidate: new templ lint rules upstream |
| mirror tests both ways | ported: exists/orphan rule pairs per pack, views included | ported: one exists/orphan pair, nodes included | ported: `go-test-exists`/`go-test-orphan`, `go-templ-test`/`go-templ-orphan` | go: doc.go, `_templ.go`, sqlc `queries/*.go` exempt |
| vendored lockfile in nix | gap: gemset.nix (TODO) | gap: deps_nix (TODO) | - | both need the nix node first |
| query budget per test | gap (TODO) | gap (TODO): Ecto telemetry | ported: pgx tracer counts queries per pool (`testdb.Pool`); `/up` held to 1 | lands with the first node that queries; go: budget asserted in each test, no separate row |
| N+1 refusal | ported: `strict_loading_by_default` | gap: Ecto never lazy-loads, an unloaded association raises | - | Ecto refuses N+1 by design; a query budget would still catch an explicit loop |
| one queue per job | gap (TODO): custom cop | gap (TODO): custom Credo check | TODO go-job-queue | lands with the first job or worker |
| JS lint and mirror | gap (TODO): no Node build | gap (TODO): no Node build | n/a: no own JS; htmx 2.0.4 vendored at `go/internal/web/static/` | go: minified htmx skipped by typos (`.typos.toml`); upstream sha256 in the README beside it, checked by hand, not by a row (candidate: a vendored-file hash row) |
| external HTTP stubs from forged JSON | ported: WebMock serving `fixtures/google` | - | - | phoenix: Bypass in the lockfile, lands with the calendar node |
| generated code coverage | ERB views via SimpleCov (rails T3 pending) | - | ported: `templ generate -stdout` diff, `sqlc diff` | templates tested through mirrored `_templ_test.go`; candidate: templ coverage of `.templ` lines |
| example reaches its body | guard in paradigm RUBY.md | - | gap | candidate: `go test -json` check that no test ends with zero assertions |
| DB per test worker | parallel_tests, `TEST_ENV_NUMBER` | - | ported: `internal/testdb`, template DB cloned per test package | template rebuilt when the migrations' digest changes |
| lockfile vendored to nix | TODO gemset-nix | - | TODO go-vendor-hash (buildGoModule) | both wait for a flake package of the app |
| check/technique | rails | phoenix | go | note |
| race detector in tests | gap; candidate: none for MRI (GVL) | - | ported: `go test -race` |  |
| compile-time query check | gap; candidate: none in ActiveRecord | - | ported: sqlc type-checks each query against the migrations |  |
