# Effort log

One row per worker per wave (root C11). Turns are the worker's tool calls;
refusals are commits the gate refused; defects are bugs found after the
gate went green. Waves: `wave-1` = M1 workers (fixtures, bench); Rails,
Phoenix and Go waves follow the hub graph.

| date | wave | build | node | tool calls | refusals | defects after green | wall time | notes |
|---|---|---|---|---|---|---|---|---|
| 2026-11-22 | wave-1 | - | bench (T1) | 51 | 1 | 2 | 10 min | refusal: name guard had no denylist in worktree (B2); defects: k6 html `.each` TypeError, a throw ended the run green after 12 checks |
| 2026-11-22 | wave-1 | - | fixtures (T1, T2) | 86 | 2 | 0 | 17 min | refusals: name guard without denylist in worktree (B2), dotted repo name misread (B3); gaps: pklith rust rows assume root workspace, no `cargo test` row |
| 2026-11-22 | wave-1 | - | fixtures (T3 follow-up) | 43 | 0 | 0 | 8 min | spec amendment over token ceiling; trimmed, notes moved to `fixtures/README.md` (ceiling not raised) |
| 2026-11-22 | scaffold | rails | rails (T1) | 220 | 4 | 2 | 34 min | refusals: names on a github URL comment, brakeman on Ruby 3.4.12 CVE (ignored until pin ships 3.4.13), bundler-audit rubyzip via license_finder, bundler-audit git pull inside hook; defects: orphan-rule trailing slash, rubocop autocorrect reordered `boot.rb` |
| 2026-11-22 | wave-2 | rails | mail | 123 | 1 | 1 | 20 min | refusal: pklith-check, eager-load glob misses pack `config/*.yml`; defect: gate `rspec` row skips `packs/*/spec` (scaffold), fix pending owner |
| 2026-11-22 | wave-3 | rails | auth | 118 | 1 | 0 | 17 min | refusal: pklith-check read working-tree `.pklith` vs tracked files; flaky: fixtures `revoke_is_200` connection reset once |
| 2026-11-22 | wave-4 | rails | availability | 159 | 1 | 2 | 24 min | refusal: erb-lint layout on multi-line `button_to`; defects: order-dependent `subclasses` spec, CHECK constraint text unstable through schema.rb; found gate defect B2 (stale schema dump), which hid B3 (parallel steps rewrite schema.rb) |
| 2026-11-22 | wave-4 | rails | calendar | 180 | 1 | 2 | 26 min | refusal: `rails-schema` (comment mismatch); defects: `net/http` never required (WebMock hid it, found by smoke run vs fake Google), schema comment drift; merge: migration timestamp collided with availability, renumbered |
| 2026-11-22 | wave-5 | rails | slots | 40 | 1 | 0 | 15 min | refusal: pklith-check stale row (fixtures committed before pack files); shared cases `fixtures/slots/{basic,dst}.json` (31) |
| 2026-11-22 | scaffold | phoenix | phoenix (T1) | 100 | 1 | 0 | 30 min | refusal: dialyzer on generated empty-router clause; gaps: licensir broken on Elixir 1.19 (own `mix gate.licenses`), pg_dump 18 `\restrict` lines, pklith reads `mix do a + b` `+`, no HEEx linter, line-only coverage |
| 2026-11-22 | scaffold | go | go (T1) | 157 | 2 | 0 | 32 min | refusals: typos & names on vendored htmx (a denylist entry matched inside a browser API name in htmx); gaps: pklith confirm reads `>&1` and quoted `;` as commands, hygiene fixer vs pg_dump trailing line, gofumpt vs gci; Go 1.26.10 GO-2026-6859 accepted until pin ships 1.26.11 |
| 2026-11-22 | scaffold | go | go (T1 htmx follow-up) | 30 | 0 | 0 | 7 min | htmx 2.0.4 vendored with upstream sha256 in a README; candidate: gate row rehashing vendored files |
| 2026-11-22 | wave-6 | rails | booking | 250 | 0 | 0 | 90 min | 5 pre-commit gate catches (packwerk edges, advisory DB clone, CHECK for numericality, seeds in test DBs, `Rails/Env`); contract 50/50; root V2 `tstzrange` not IMMUTABLE ∴ `tsrange` on UTC timestamps; 2 missing graph edges (hub B1, B2) |
| 2026-11-22 | wave-7 | rails | reminder | 57 | 1 | 0 | 10 min | refusal: reek (ControlParameter, UtilityFunction, NestedIterators); stale reminder detected by SEQUENCE, not start (A → B → A) |
| 2026-11-22 | wave-8 | go | mail | 45 | 0 | 0 | 30 min | ~45 golangci-lint findings fixed pre-commit; own RFC 5545 reader and fake SMTP server in tests; wording matches Rails byte for byte |
| 2026-11-22 | wave-8 | phoenix | mail | 78 | 0 | 0 | 17 min | ~30 Credo strict findings and 1 Dialyzer underspec fixed pre-commit; Credo's 10-dependency cap forced facade + internals; real SMTP round trip via Mailpit API in tests |
| 2026-11-22 | wave-9 | phoenix | auth | 94 | 4 | 0 | 18 min | refusals: Credo (pipes, nested calls, cond) ×3, excellent_migrations index on new table; router boundary cycle (orchestrator: outbound-only check) |
| 2026-11-22 | wave-9 | go | auth | 114 | 2 | 0 | 24 min | refusals: go mod tidy (rivertype direct), go-arch-lint self edge for `auth/queries`; ~150 hand-written lines for session, flash, CSRF |
| 2026-11-22 | wave-10 | phoenix | calendar | 115 | 1 | 1 | 22 min | ~25 Credo findings, Dialyzer (Ecto.Multi, 2 loose specs) pre-commit; refusal: hook compiles working tree, not staged; defect: 200 ms test timeout flaked under full parallel gate |
| 2026-11-22 | wave-10 | go | calendar | 141 | 1 | 0 | 24 min | refusal: editorconfig on spaces copied from `.sql` into generated `.sql.go`; golangci-lint caps issues per linter (use `--max-same-issues 0 --max-issues-per-linter 0`); gosec G407 false positive on random-nonce GCM |
| 2026-11-22 | wave-10 | phoenix | availability | 176 | 1 | 0 | 33 min | refusal: excellent_migrations check constraints on new tables; Credo dependency count includes Boundary manifest & spec types; found Rails defect: `parameterize` keeps `-` ∴ "Follow-up" refused |
| 2026-11-22 | wave-10 | go | availability | 145 | 2 | 0 | 31 min | refusals: editorconfig (indented SQL into generated Go), typos (`2nd`); go-test not in pre-commit hook ∴ commit can pass with failing tests |
| 2026-11-22 | wave-11 | go | slots | 40 | 0 | 0 | 25 min | 31/31 shared cases unchanged; 26 golangci-lint findings fixed pre-commit; DST via explicit offset probing (no stdlib `periods_for_local`) |
| 2026-11-22 | wave-11 | phoenix | slots | 40 | 0 | 0 | 13 min | 31/31 shared cases unchanged; 6 Credo findings fixed pre-commit; DST via `DateTime.from_naive/3` (`:gap`, `:ambiguous`) |
| 2026-11-22 | backprop | rails | availability (T3) | 43 | 2 | 0 | 14 min | question key per README; shared `fixtures/questions/keys.json` (15); phoenix & go letter tables are partial copies of I18n's (ħ ŧ ẞ ĳ ĸ ŀ ŋ ŉ × differ) |
| 2026-11-22 | backprop | all | availability (T3 parity) | 86 | 0 | 0 | 13 min | one I18n letter table (195) generated into `fixtures/questions/transliterate.json`; 24 shared key cases pass ×3; Go embeds a gate-checked copy |
| 2026-11-22 | wave-12 | phoenix | booking | 216 | 2 | 3 | 37 min | contract 50/50 ×2; HTTP race 1 × 303 / 49 × 409 ×4; defects: deadlock `40P01` → 500 under HTTP race (B7), sandboxed async tests deadlock on same slot, `assign/3` in controller template |
| 2026-11-22 | wave-12 | go | booking | 214 | 2 | 0 | 47 min | contract 50/50; HTTP race 1 × 303 / 49 × 409 ×6; deadlock `40P01` caught pre-commit by own race (B1); refusals: editorconfig (sqlc-copied SQL indent), templ generate `-path`; `golangci-lint --fix` unsafe for dupword & noinlineerr |
| 2026-11-22 | wave-13 | phoenix | reminder | 67 | 1 | 0 | 15 min | refusal: Credo (12 deps on facade, alias order, nested call); contract 50/50; phoenix build complete |
| 2026-11-22 | wave-12 | go | booking (T5 lock removal) | 35 | 2 | 0 | 15 min | refusals: itok ×2 (spec ceiling); HTTP race 1/49 ×10; in-process worst case: deadlock chains up to 19 s (1 s `deadlock_timeout` each) — latency tail the lock hid |
| 2026-11-22 | wave-13 | go | reminder | 55 | 0 | 0 | 45 min | contract 50/50; go build complete; tests use an in-memory Bookings (arch-lint applies to tests), real end to end in `cmd/calendex` |
| 2026-11-22 | backprop | rails | booking (B7) + bench race | 90 | 2 | 0 | 27 min | HTTP race reproduced 40P01 on Rails (1/10 runs at 2 workers → 49 × 500); fixed, 50/50 runs clean; `bench/race.js` + `run-race.sh`; flaky coverage traced to calendar `show.html.erb` (16.67% in one parallel merge) |
| 2026-11-22 | wave-14 | - | bench (T2 + V12 check) | 75 | 0 | 0 | 20 min | one `seed.sql` for every build; contract 50/50 ×3 in production mode; V12: Go = Rails, Phoenix differs on 18 timestamp declarations (`timestamp` vs `timestamp(6)`) |
| 2026-11-22 | backprop | phoenix | B2 timestamp(6) | 23 | 1 | 0 | 6 min | schema check: all three product schemas equal (root V12) |
| 2026-11-22 | backprop | rails | T5 coverage flake (+T3) | 60 | 0 | 0 | 21 min | cause: a template compiled twice in one process resets its eval coverage (rspec-rails `""` stub under the real path) ∴ 16.67% by spec order; fix: `render_views` everywhere, layout strict locals, recompile guard; 5 green gates in a row |
| 2026-11-22 | wave-14 | - | bench (T3, T6 + runner) | 260 | 2 | 1 | 32 min | smoke pipeline ×3 builds; p95 budget 200 ms; found Go race stalls (2/7 runs: 0 wins, 43–44 timeouts — deadlock cycles × 1 s `deadlock_timeout` × retries exhaust the pool); Phoenix race test flaked once (pool checkout) |
