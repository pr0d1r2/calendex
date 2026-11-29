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
sib|corpus|feature corpus ∀ build
sib|analytics|side research: booking analytics in SQL, Go, PySpark, Spark Connect

## §C CONSTRAINTS

- C1: 1 pinned nixpkgs (`flake.lock`) gives ∀ toolchain & service; spec tools from pklith catalog.
- C2: ⊥ Homebrew, ⊥ global gems | hex | go installs; per-build deps vendored by build (`Gemfile.lock`, `mix.lock`, `go.sum`).
- C3: `process-compose.yml` runs PostgreSQL (5432), Mailpit (1025, 8025), fake Google (3110) for dev, tests & bench.

## §I INTERFACES

- cmd: `nix develop` → shell w/ ∀ tool on PATH.
- cmd: `process-compose up` → services of C3.
- file: `flake.nix`, `flake.lock`, `process-compose.yml`; `shell-env.sh` (shellHook env).

## §V INVARIANTS

V1: `nix develop -c <tool> --version` exits 0 ∀ tool of C1.
V2: 1 PostgreSQL major ∀ build (`.:C2`).

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M1 | dev shell & services | T1, T2, T3, T4, T5 | V1 green; `process-compose up` → 3 services healthy |

id|status|task|cites
T1|x|flake dev shell w/ C1 tools|V1,C1
T2|x|process-compose services|C3,V2
T3|.|`ruby_3_4` ≥ 3.4.13 when pin has it (CVE-2026-132825); drop brakeman ignore|C1
T4|.|`go` ≥ 1.26.11 when pin has it (GO-2026-6859); drop `go/govulncheck.ignore` line|C1
T5|x|keep tool caches in `.data/`: mix_audit clone → `HOME=.data/mix-audit`|C2

## §B BUGS

id|date|cause|fix
B1|2026-11-22|workers shared test DB names on 1 server; ∴ `CALENDEX_WORKER` suffix (root B4)|`.:C11`
B2|2026-11-22|golangci-lint cache shared across worktrees ∴ stale `nolintlint` finding; `GOLANGCI_LINT_CACHE` in `.data/`|C2
B3|2026-11-29|shellHook used `$PWD` ∴ stray `.data/` in subdirs|C2
