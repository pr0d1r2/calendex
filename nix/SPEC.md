# SPEC

## §G GOAL

`flake.nix` dev shell & local services: 1 command → ∀ toolchain & service ready on owner's macOS machine (`.:C3`).

## §N NAV

rel|path|lens
up|.|-
self|nix|flake, dev shell, pinned toolchains, local services (PostgreSQL, Mailpit, fake Google) via process-compose
sib|scripts|gate: `.pklith`, rendered `hk.pkl`, name guard, mirror-test checks, effort recorder
sib|fixtures|fake Google server (Rust) & forged JSON in `fixtures/google/`
sib|bench|k6 scripts, shared contract suite, seed data, results & effort log
sib|rails|rails build: Rails 8, Hotwire, Solid Queue
sib|phoenix|phoenix build: Phoenix LiveView, Ecto, Oban
sib|go|go build: chi, templ + htmx, pgx + sqlc, River

## §C CONSTRAINTS

- C1: nixpkgs pinned in `flake.lock`; Ruby, Elixir + OTP, Go, Rust, PostgreSQL, Mailpit, k6, process-compose, hk, sherd, microlith, itok from it; spec tools from pklith catalog.
- C2: ⊥ Homebrew, ⊥ global gems | hex | go installs; per-build deps vendored by build (`Gemfile.lock`, `mix.lock`, `go.sum`).
- C3: `process-compose.yml` runs PostgreSQL (5432), Mailpit (1025, 8025), fake Google (3110) for dev, tests & bench.

## §I INTERFACES

- cmd: `nix develop` → shell w/ ∀ tool on PATH.
- cmd: `process-compose up` → services of C3.
- file: `flake.nix`, `flake.lock`, `process-compose.yml`.

## §V INVARIANTS

V1: `nix develop -c <tool> --version` exits 0 ∀ tool of C1.
V2: 1 PostgreSQL major ∀ build (`.:C2`).

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M1 | dev shell & services | T1, T2, T3 | V1 green; `process-compose up` → 3 services healthy |

id|status|task|cites
T1|.|flake dev shell w/ C1 tools|V1,C1
T2|.|process-compose services|C3,V2
T3|.|bump `ruby_3_4` to ≥ 3.4.13 once nixpkgs-lock ships it (CVE-2026-132825); drop its `rails/config/brakeman.ignore` entry|C1

## §B BUGS

id|date|cause|fix
