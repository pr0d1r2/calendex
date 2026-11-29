# SPEC

## §G GOAL

feature corpus: per product feature, how each build does it, side by side; study set for Rails dev → Phoenix, Go (owner, 2026-11-29).

## §N NAV

rel|path|lens
up|.|-
self|corpus|feature corpus ∀ build
sib|nix|flake, dev shell, pinned toolchains, local services (PostgreSQL, Mailpit, fake Google) via process-compose
sib|scripts|gate: `.pklith`, rendered `hk.pkl`, name guard, mirror-test checks, effort recorder
sib|fixtures|fake Google server (Rust) & forged JSON in `fixtures/google/`
sib|bench|k6 scripts, shared contract suite, seed data, results & effort log
sib|rails|rails build: Rails 8, Hotwire, Solid Queue
sib|phoenix|phoenix build: Phoenix LiveView, Ecto, Oban
sib|go|go build: chi, templ + htmx, pgx + sqlc, River
sib|analytics|side research: booking analytics in SQL, Go, PySpark, Spark Connect

## §C CONSTRAINTS

- C1: 1 page / feature; template: what (root ids) · side by side (rails \| phoenix \| go (chi) \| go-fiber) · Rails → stack · what differs & why (§B rows) · exercises.
- C2: cite path + symbol, ⊥ line numbers. excerpt ≤ 12 lines, verbatim; gofmt tabs → 4 spaces (MD010).
- C3: plain English, ⊥ caveman. reads code, ⊥ owns code: finding → owning node §B, page cites it.

## §I INTERFACES

- file: `corpus/README.md` index; `corpus/<feature>.md`.
- cmd: `scripts/corpus-paths.sh corpus/*.md`.

## §V INVARIANTS

V1: ∀ backticked node path cited before `## Exercises` exists (gate `corpus-paths`, any change).
V2: ∀ symbol tied to cited path (`` `P`, `S` `` · `` `S` in `P` `` · `` `S` (`P`) ``) → last name ∈ P as word (same gate); path only nearby ⊥ tie.

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M1 | corpus | T1 | 10 pages, V1 green |
| M2 | symbol check | T2 | cited symbols checked in gate, V2 green |

id|status|task|cites
T1|x|10 feature pages, index, path check|C1,V1
T2|x|symbol check: cited `Module.fun` / `Type.Method` still defined|C2,V2

## §B BUGS

id|date|cause|fix
