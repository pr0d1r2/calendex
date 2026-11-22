# SPEC

## §G GOAL

Rails 8 build of root spec; model for `phoenix` & `go` (`.:C11`).

## §F FEDERATION

dir|owns|⊥owns|tokens
packs|hub: 7 product nodes|build wiring (`rails` root)|-

## §N NAV

rel|path|lens
up|.|-
self|rails|rails build: Rails 8, Hotwire, Solid Queue
sib|nix|flake, dev shell, pinned toolchains, local services (PostgreSQL, Mailpit, fake Google) via process-compose
sib|scripts|gate: `.pklith`, rendered `hk.pkl`, name guard, mirror-test checks, effort recorder
sib|fixtures|fake Google server (Rust) & forged JSON in `fixtures/google/`
sib|bench|k6 scripts, shared contract suite, seed data, results & effort log
sib|phoenix|phoenix build: Phoenix LiveView, Ecto, Oban
sib|go|go build: chi, templ + htmx, pgx + sqlc, River

## §C CONSTRAINTS

- C1: Ruby & Rails from nix (`nix` C1), YJIT on in production; `Gemfile.lock` vendored via `gemset.nix`.
- C2: packwerk + packs-rails; packs in `packs/<node>/` w/ `package.yml`, own `app/`, `spec/`, factories; app shell (`app/`, `config/`) names no pack.
- C3: Hotwire: Turbo + Stimulus via importmap; ⊥ Node build.
- C4: Solid Queue on same PostgreSQL; 1 queue per job class.
- C5: gate = paradigm `docs/RUBY.md` rows: rubocop (all cops + plugins), reek, flog, flay, brakeman, bundler-audit, license allow-list, erb_lint, schema from empty = `db/schema.rb`, database_consistency, packwerk validate & check, SimpleCov 100% lines & branches & methods, mirror specs both ways, query budget & N+1 (`strict_loading` default), production eager-load.
- C6: tests: RSpec, FactoryBot, Capybara, shoulda-matchers, WebMock serving `fixtures/google` bytes, parallel_tests (DB per worker).
- C7: serve on 3101; tuning per `.:C8`.

## §I INTERFACES

- http: root `.:§I` on port 3101.
- file: build's own lockfile & migrations.

## §V INVARIANTS

V1: `bench/contract` green against this build (`.:V1`).
V2: SimpleCov 100% lines & branches & methods; ratchet ⊥ falls.
V3: mirror test ∀ source file & ⊥ orphan test.
V4: ∀ node dep ∈ hub §C graph; violation refused by build's boundary tool.

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M2 | rails build | T1, T2, T3, T4 | ∀ hub node green; V1 green |

id|status|task|cites
T1|x|scaffold app & gate rows (C5)|V2,V3,V4
T2|x|waves: mail → auth → availability, calendar → slots → booking → reminder|V1
T3|.|SimpleCov `cover_views`: measure ERB, ⊥ only mirrored view specs (paradigm `docs/RUBY.md` coverage row)|V2
T4|.|integration row: specs vs running fake Google w/o WebMock (catches unrequired libs, calendar B1)|V1

## §B BUGS

id|date|cause|fix
B1|2026-11-22|gate `rspec` row ran `parallel_rspec` w/o `packs/*/spec` ∴ pack specs never ran in gate; coverage read 37%|V2
B2|2026-11-22|gate `rails-schema`: Rails 8.1 `db:migrate` on empty DB loads leftover `SCHEMA` file ∴ migrations unchecked after 1st run; ∴ `rm -f` it first|V2
B3|2026-11-22|gate `database-consistency` ran `db:prepare`, which rewrites `db/schema.rb` while parallel `rails-schema` diffs it; ∴ `db:schema:load` (read only)|V2
