# SPEC

## §G GOAL

gate this repo refuses on: hk steps rendered by pklith from `.pklith`; name guard; per-build rows (`.:C12`).

## §N NAV

rel|path|lens
up|.|-
self|scripts|gate: `.pklith`, rendered `hk.pkl`, name guard, mirror-test checks, effort recorder
sib|nix|flake, dev shell, pinned toolchains, local services (PostgreSQL, Mailpit, fake Google) via process-compose
sib|fixtures|fake Google server (Rust) & forged JSON in `fixtures/google/`
sib|bench|k6 scripts, shared contract suite, seed data, results & effort log
sib|rails|rails build: Rails 8, Hotwire, Solid Queue
sib|phoenix|phoenix build: Phoenix LiveView, Ecto, Oban
sib|go|go build: chi, templ + htmx, pgx + sqlc, River
sib|corpus|feature corpus ∀ build
sib|analytics|side research: booking analytics in SQL, Go, PySpark, Spark Connect

## §C CONSTRAINTS

- C1: ∀ gate row in `.pklith`, rendered by `pklith`.
- C2: name guard reads `.private/denylist` (git-excluded) + employer & offer names; refuses commit & push (`.:V14`).
- C3: build rows per build §C.

## §I INTERFACES

- file: `.pklith`, `hk.pkl`, `.private/denylist` (local only).
- cmd: `scripts/effort.sh build wave node calls refusals defects wall [notes]` → `bench/effort.md` row.
- hook: `.githooks/commit-msg` → `names.sh` on message & staged paths.

## §V INVARIANTS

V1: staged text, path | message matching denylist → commit refused.
V2: `hk.pkl` = `pklith gen` of `.pklith` (drift refused).

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M1 | gate skeleton | T1, T2, T3 | hk green on clean tree; planted name refused |

id|status|task|cites
T1|x|`.pklith` skeleton, spec tool rows|V2
T2|x|name guard step|V1
T3|x|effort recorder|-

## §B BUGS

id|date|cause|fix
B1|2026-11-22|`names.sh` sought denylist in worktree ∴ its commits refused (root B2)|`.:V14`
B2|2026-11-22|`names.sh` repo pattern cut at dot: `crates.io-index` → `crates` (root B3)|`.:V14`
B3|2026-11-22|denylist substring hit an htmx API name; `re:` entries match whole words|`.:V14`
B4|2026-11-29|names read contents only ∴ message & paths unchecked|V1
B5|2026-11-29|`fixtures/google/*.json` ∉ test globs ∴ ran ⊥ test|`.:C5`
