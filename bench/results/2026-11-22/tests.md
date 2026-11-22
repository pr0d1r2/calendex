# Test suites

Run of 2026-11-22 (root V16, bench:V4, bench:T14), on the machine in
`machine.md`, after the load runs (no server running), commit `541f642`
plus the bench/results files. Versions: `versions.md`.

| item | rails | phoenix | go |
|---|---|---|---|
| tests | 718 RSpec examples | 741 ExUnit tests | 567 top-level tests + 57 subtests = 624 (`go test -json`, `pass` events) |
| test files | 108 | 117 | 61 |
| test LOC | 3 830 | 5 988 | 9 537 |
| code files | 128 | 123 | 81 |
| code LOC | 2 051 | 5 467 | 5 160 |
| test LOC : code LOC | 1.87 | 1.10 | 1.85 |
| suite serial, s | 5.93 (5.88–6.00) | 2.56 (2.54–2.57) | 21.66 (20.76–22.13) |
| suite parallel, s | 5.37 (4.48–5.42) | 1.54 (1.44–2.15) | 5.76 (4.33–5.78) |
| coverage kinds | lines, branches, methods (SimpleCov, ERB views included via `cover_views`) | lines (ExCoveralls; `~H` templates are in `.ex` files) | statements of hand-written code (`go tool cover`, generated files filtered) |
| coverage | lines 1183/1183 = 100 %, branches 160/160 = 100 %, methods 261/261 = 100 % | lines 100.0 % | statements 100.0 % (the go-test row refuses less) |
| gate steps of the build, warm, s | 9 (15 steps) | 5 (12 steps) | 8 (14 steps) |
| mutation score | gap: no tool wired (candidate: mutant) | gap: no tool wired (candidate: muzak or exavier) | gap: no tool wired (candidate: gremlins or go-mutesting) |
| flaky reruns observed | 3 (1 open, see below) | 3 (all fixed) | 0 |

## How each number was taken

- **Suite times**: median (min–max) of 3 runs per mode, measured with
  `/usr/bin/time -p` inside `nix develop` (the shell's own start-up not
  counted), servers stopped, one suite at a time.
  - rails serial: `bundle exec rspec spec packs/*/spec`; parallel:
    `bundle exec parallel_rspec -n 10 spec packs/*/spec` (one DB per
    worker, 10 = cores). Both write coverage (SimpleCov runs in every
    spec process, as in the gate).
  - phoenix serial: `MIX_ENV=test mix test --max-cases 1`; parallel:
    `mix test` (ExUnit default `max_cases` = 2 × schedulers = 20, async
    tests sandboxed in one DB). Coverage from one `mix coveralls` run
    (1.88 s).
  - go serial: `go test -race -count=1 -p 1 -parallel 1 ./...`;
    parallel: `go test -race -count=1 ./...` (default `-p` = 10). The
    race detector stays on, as in the go-test gate row; it slows Go
    several times over, which the other builds do not pay.
- **LOC**: `tokei` 14.0.0 (`nixpkgs#tokei`), code lines only (no
  comments, no blanks), over tracked files. Counting rule: hand-written
  source only. Test = rails `spec/` and `packs/*/spec/`, phoenix `test/`
  (support modules included), go `*_test.go` (templ tests included);
  code = everything else in the build: rails `.rb`, `.erb`, `.rake`,
  `bin/*`, `Gemfile`, `Rakefile`, `config.ru` (config and migrations
  included); phoenix `.ex`, `.exs` (config, `mix.exs`, migrations
  included); go `.go`, `.templ`, `.sql` (migrations and sqlc query
  sources included). Excluded as generated: rails `db/schema.rb`, go
  `db/schema.sql` and the 25 Go files marked `// Code generated … DO NOT
  EDIT.` (templ `_templ.go`, sqlc `queries/*.go`); phoenix
  `structure.sql` is not `.ex`. Not counted: YAML, JSON, Markdown, CSS,
  JS (the vendored htmx, LiveView's and Stimulus' bootstrap).
- **Gate time**: `hk check --all -S <the build's rows>`, run on a warm
  worktree (second run: dialyzer PLT, golangci-lint and compile caches
  present). hk's JSON output reports no per-step duration, so the steps
  of one build are timed together. rails: rubocop, reek, flog, flay,
  erb-lint, brakeman, packwerk-validate, packwerk-check, yamllint,
  bundler-audit, licenses, rails-schema, database-consistency,
  eager-load, rspec. phoenix: mix-format, mix-compile, credo, sobelow,
  dialyzer, excellent-migrations, mix-deps-audit, hex-audit,
  mix-licenses, phoenix-schema, prod-compile, coveralls. go: gofmt,
  go-yamllint, go-vet, golangci-lint, go-arch-lint, templ-fmt,
  sqlc-diff, templ-generate, go-mod-tidy, govulncheck, go-licenses,
  go-build, go-schema, go-test. The whole gate (all builds, shared
  rows, fixtures, bench): 77 s warm, 132 s on the first run in this
  worktree.

## Flaky reruns observed

From `bench/effort.md`, `bench/learnings.md` and this run.

| build | where | what | status |
|---|---|---|---|
| rails | this run | 1 failing example in 1 of 13 full-suite runs (serial; its output and seed were not kept); the 6 serial reruns after it green | open: not reproduced |
| rails | backprop T5 | line coverage 16.67 % for calendar `show.html.erb` in one parallel merge: a template compiled twice reset its eval coverage | fixed: recompile guard |
| rails | backprop B7 | HTTP race gave 49 × 500 (`40P01`) in 1 of 10 runs at 2 Puma workers | fixed: retry, then day locks (B8) |
| phoenix | wave-10 calendar | a 200 ms test timeout flaked under the full parallel gate | fixed: timeouts shortened only where waited out |
| phoenix | wave-12 booking | sandboxed async tests deadlocked on the same slot | fixed in wave |
| phoenix | wave-14 bench smoke | race test flaked once (pool checkout) | fixed: day locks (B8) |
| phoenix | this run | 0 failures in 7 suite runs | - |
| go | - | none recorded; 0 failures in 8 suite runs here | - |
| shared (fixtures) | wave-3 auth and this run's first gate | fake Google test `revoke_is_200`: connection reset by peer | open: 2 occurrences, green on rerun |
