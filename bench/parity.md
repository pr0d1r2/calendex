# Tooling parity

One row per check or test technique any build has (root V17, C12). Each
build cell says `ported` with its tool, an equivalent, or `gap` with a
candidate tool. Rows follow the Rails gate rows in `.pklith` (rails C5,
paradigm `docs/RUBY.md` gate map), then the techniques another build adds.
A `-` cell is not yet filled by that build's worker.

## Rails gate rows

| check/technique | rails | phoenix | go | note |
|---|---|---|---|---|
| style lint, every rule on | rubocop, all cops + plugins | - | ported: golangci-lint, `default: all`, 8 off each with its reason in `go/.golangci.yml` | go also has `gofmt` and `go vet` rows, as C4 names them |
| code smells | reek | - | equivalent: golangci-lint's gocritic, revive, unparam, nestif, ireturn and the rest of the all set | no Go tool names smells as reek does; covered by linter rules, not one smell catalogue |
| method complexity threshold | flog ≤ 20 (`rake gate:flog`) | - | equivalent: golangci-lint gocognit ≥ 20, cyclop 10, funlen 40 lines | cognitive complexity is not flog's ABC score; thresholds chosen to match intent |
| structural duplication | flay mass 16 (`rake gate:flay`) | - | equivalent: golangci-lint dupl, 100 tokens | token threshold, not AST mass |
| view lint | erb_lint | - | partial: `templ fmt` diff + `templ generate` diff rows | gap: no templ linter (a11y, attribute rules); candidate: new templ lint rules upstream |
| security scan | brakeman, confidence 1, ignore file | - | equivalent: gosec inside golangci-lint (all rules) | no separate row; findings fail golangci-lint |
| boundary config valid | packwerk validate | - | ported: go-arch-lint reads and validates `go/.go-arch-lint.yml` in its check | one row does both |
| boundary violations | packwerk check | - | ported: go-arch-lint check, edges = go/internal C1 | external test packages need a self edge (`db`) |
| YAML lint | yamllint relaxed | - | ported: `go-yamllint` row on `go/**/*.yml, *.yaml` | |
| dependency vulnerabilities | bundler-audit | - | ported: govulncheck (symbol reachability), `go/govulncheck.ignore` | GO-2026-6859 (stdlib, go1.26.10) accepted until nixpkgs ships go1.26.11; govulncheck has no ignore file, so the row filters its JSON with jq |
| licence allow-list | `rake gate:licenses`, `config/licenses.yml` | - | ported: go-licenses check, allow-list in the row | own packages ignored: no LICENSE file yet (root C13) |
| schema from empty | `db:migrate` on empty DB = `db/schema.rb` | - | ported: goose up on empty DB, `pg_dump --schema-only` = `go/db/schema.sql` | `--restrict-key` pins pg_dump 18's random `\restrict` line; final blank line dropped, which the hygiene fixer strips |
| models vs schema consistency | database_consistency | - | partial: `sqlc diff` (queries type-check against migrations, generated code current) | gap: no check of constraints vs code; candidate: `sqlc vet` rules |
| production loads without dev deps | eager-load, `BUNDLE_WITHOUT` | - | equivalent: `go build -trimpath` of `cmd/calendex` | Go compiles every package; no lazy loading to catch |
| tests + coverage | rspec, SimpleCov 100% lines, branches, methods | - | ported: `go test -race`, 100% statements of hand-written code | gap: no branch or method coverage in Go (statements only); candidate: gobco (branch coverage) |
| coverage ratchet per file | `.simplecov_baseline.yml` | - | gap: total 100% leaves no floor to ratchet | candidate: a per-file floor file read from `go tool cover -func` once below 100% is allowed |
| generated code coverage | ERB views via SimpleCov (rails T3 pending) | - | gap: `_templ.go` and sqlc packages dropped from the coverage profile | templates tested through mirrored `_templ_test.go`; candidate: templ coverage of `.templ` lines |
| mirror tests both ways | `exists`/`orphan` pklith rules per pack | - | ported: `go-test-exists`/`go-test-orphan`, `go-templ-test`/`go-templ-orphan` | doc.go, `_templ.go`, sqlc `queries/*.go` exempt |
| example reaches its body | guard in paradigm RUBY.md | - | gap | candidate: `go test -json` check that no test ends with zero assertions |
| DB per test worker | parallel_tests, `TEST_ENV_NUMBER` | - | ported: `internal/testdb`, template DB cloned per test package | template rebuilt when the migrations' digest changes |
| lockfile vendored to nix | TODO gemset-nix | - | TODO go-vendor-hash (buildGoModule) | both wait for a flake package of the app |
| query budget, N+1 | TODO; `strict_loading_by_default` | - | ported: pgx tracer counts queries per pool (`testdb.Pool`); `/up` held to 1 | budget asserted in each test, no separate row |
| one queue per job kind | TODO job-queue-cop | - | TODO go-job-queue | lands with the first job |
| JS lint and mirror | TODO, no Node build | - | n/a: no own JS; htmx vendored | htmx not yet committed: the name guard matches a denylist entry inside htmx source (see go T1 report) |

## Techniques Rails lacks

| check/technique | rails | phoenix | go | note |
|---|---|---|---|---|
| race detector in tests | gap; candidate: none for MRI (GVL) | - | ported: `go test -race` | |
| dependency files tidy and verified | gap; candidate: `bundle lock --check` row | - | ported: `go mod tidy -diff`, `go mod verify` | |
| generated code current | gap (no generated code) | - | ported: `templ generate -stdout` diff, `sqlc diff` | |
| compile-time query check | gap; candidate: none in ActiveRecord | - | ported: sqlc type-checks each query against the migrations | |
| formatter as gate | rubocop layout cops | - | ported: gofmt, gofumpt, goimports | |
