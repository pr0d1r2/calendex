# Tooling parity

One row per check or test technique any build has (root V17, C12): per
build `ported` with the tool, or `gap` with a candidate tool (an existing
one, or a new-tool idea). Gate row ids are the `.pklith` ids. `-` = that
build has not filled its column yet.

| check / technique | rails | phoenix | go | note |
| --- | --- | --- | --- | --- |
| style lint, every rule on | ported: rubocop, all cops + plugins | ported: `credo --strict`, every opt-in check on | - | phoenix turns off no check; Specs skips mix.exs and migrations, ModuleDependencies skips the three shell modules, each with its reason in `.credo.exs` |
| formatter | ported: rubocop layout cops | ported: `mix format --check-formatted` + HTMLFormatter for HEEx | - | |
| code smells | ported: reek | ported: credo design and refactor checks | - | credo has no reek-style feature-envy or data-clump detectors; candidate: new credo plugin |
| complexity score per method | ported: flog (`rake gate:flog`) | ported: credo `ABCSize` (max 30) | - | different metric: flog weighs calls, ABCSize counts assignments, branches, conditions |
| structural duplication | ported: flay (`rake gate:flay`) | ported: credo `DuplicatedCode` (mass 25) | - | |
| template lint | ported: erb_lint | gap: no HEEx linter; HTMLFormatter and LiveView's compile-time template checks only | - | candidate: new tool, a HEEx linter as a credo plugin over `Phoenix.LiveView.Tokenizer` |
| security scan | ported: brakeman | ported: sobelow (`.sobelow-conf`, Config.HTTPS accepted: local only) | - | |
| boundary config valid | ported: `packwerk validate` | ported: Boundary compiler (unknown dep, cycle) in `mix-compile` | - | |
| boundary calls checked | ported: `packwerk check` | ported: Boundary compiler, `--warnings-as-errors` | - | Boundary checks calls and macro uses, not alias references (off by default) |
| node graph = spec graph | gap: package.yml read by hand against the hub C1 | ported: each node's test parses `phoenix/lib/SPEC.md` C1 and compares Boundary deps | - | candidate for rails: a spec per package.yml reading `rails/packs/SPEC.md` |
| YAML lint | ported: yamllint | n/a: no YAML in phoenix | - | |
| dependency CVEs | ported: bundler-audit | ported: `mix deps.audit` (mix_audit) | - | |
| retired dependencies | gap | ported: `mix hex.audit` | - | candidate for rails: `gem yank` status check, new-tool idea |
| licence allow-list | ported: `rake gate:licenses` | ported: `mix gate.licenses` (own Mix task) | - | licensir (phoenix C5) crashes on Elixir 1.19: `Mix.Dep.loaded/1` is gone; upstream ask to file |
| schema from empty | ported: `db/schema.rb` diff | ported: `priv/repo/structure.sql` diff via `mix ecto.dump` | - | pg_dump 18 writes random `\restrict` keys; phoenix's `ecto.dump` alias drops them |
| models vs schema | ported: database_consistency | gap | - | candidate: new tool comparing Ecto schemas with the database (nullability, lengths, unique indexes vs validations) |
| migration safety | gap | ported: excellent_migrations | - | candidate for rails: strong_migrations |
| production loads without dev gems | ported: eager-load row | ported: `MIX_ENV=prod mix compile --warnings-as-errors` | - | |
| compiler warnings are errors | gap: Ruby has no compile step; `ruby -w` unchecked | ported: `mix compile --force --warnings-as-errors` | - | candidate for rails: run specs with `RUBYOPT=-W:deprecated` and fail on output |
| static type analysis | gap | ported: Dialyzer (`mix dialyzer`, flags error_handling, extra_return, missing_return, underspecs) | - | candidate for rails: sorbet or steep |
| tests | ported: RSpec + parallel_tests (DB per worker) | ported: ExUnit, Ecto SQL Sandbox `async: true` | - | |
| line coverage 100% | ported: SimpleCov | ported: ExCoveralls | - | |
| branch coverage 100% | ported: SimpleCov | gap | - | the Erlang cover tool counts lines only; candidate: new tool, branch counters via a compiler tracer |
| method coverage 100% | ported: SimpleCov | gap | - | same cause; candidate: derive per-function coverage from cover's line data |
| coverage ratchet | ported: `.simplecov_baseline.yml` | ported: 100% floor in `coveralls.json` | - | at 100% the floor is the ratchet |
| view coverage | gap: rails T3 (`cover_views`) | ported: templates are `~H` in `.ex` files, so line coverage reaches them | - | |
| mirror tests both ways | ported: exists/orphan rule pairs per pack, views included | ported: one exists/orphan pair, nodes included | - | |
| vendored lockfile in nix | gap: gemset.nix (TODO) | gap: deps_nix (TODO) | - | both need the nix node first |
| query budget per test | gap (TODO) | gap (TODO): Ecto telemetry | - | lands with the first node that queries |
| N+1 refusal | ported: `strict_loading_by_default` | gap: Ecto never lazy-loads, an unloaded association raises | - | Ecto refuses N+1 by design; a query budget would still catch an explicit loop |
| one queue per job | gap (TODO): custom cop | gap (TODO): custom Credo check | - | lands with the first job or worker |
| JS lint and mirror | gap (TODO): no Node build | gap (TODO): no Node build | - | |
| external HTTP stubs from forged JSON | ported: WebMock serving `fixtures/google` | - | - | phoenix: Bypass in the lockfile, lands with the calendar node |
