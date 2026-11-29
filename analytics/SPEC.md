# SPEC

## §G GOAL

same booking analytics by 4 engines (PostgreSQL SQL, Go over Parquet, PySpark, Go via Spark Connect): parity & cost; owner trains toward Go & Spark (owner, 2026-11-22).

## §N NAV

rel|path|lens
up|.|-
self|analytics|side research: booking analytics in SQL, Go, PySpark, Spark Connect
sib|nix|flake, dev shell, pinned toolchains, local services (PostgreSQL, Mailpit, fake Google) via process-compose
sib|scripts|gate: `.pklith`, rendered `hk.pkl`, name guard, mirror-test checks, effort recorder
sib|fixtures|fake Google server (Rust) & forged JSON in `fixtures/google/`
sib|bench|k6 scripts, shared contract suite, seed data, results & effort log
sib|rails|rails build: Rails 8, Hotwire, Solid Queue
sib|phoenix|phoenix build: Phoenix LiveView, Ecto, Oban
sib|go|go build: chi, templ + htmx, pgx + sqlc, River
sib|corpus|feature corpus ∀ build

## §C CONSTRAINTS

- C1: research, ⊥ product: ⊥ app code, app DB, root §I. reads `.:V12` `bookings` shape only.
- C2: pinned nixpkgs only (`paradigm/V20`): python3 + pyspark 4.1.1, pyarrow, psycopg, pytest; ruff; jdk21. Spark local & Connect server = PySpark's jars; `pkgs.spark` 4.0.1 ⊥ (B1).
- C3: rows: `.:V12` columns; Parquet buffers `buffer_*_min` int (⊥ interval type), times UTC µs instants; PG copy: `interval`, `timestamp(6)`, ⊥ exclusion (rows overlap), ⊥ index. whole seconds, except tiny row 14 (sub-second `created_at`, B3); lead ≤ 90 d. data in `.data/analytics/`, ⊥ committed.
- C4: gate rows `analytics-*` (`.pklith`) copy go/'s set; mirror tests; Go = own module `go/` here, ⊥ touches root `go/`.
- C5: timings only via `run.sh`, quiet machine, ≥ 5 runs, median (min–max); 100m iff disk ≥ ~36 GB (~360 B/row).
- C6: owner tz = `Europe/Warsaw`.

## §I INTERFACES

query|rows|key|values (= answer row after key)
q1_heatmap|active|ISO weekday, hour of local `start_at`|bookings
q2_cancel_rate|all|`event_type_id`, local `YYYY-MM`|total, cancelled, `rate_bp` = cancelled × 10000 div total
q3_lead_time|all|`event_type_id`|bookings, p50, p95 of ⌊`start_at`⌋ − ⌊`created_at`⌋ s (each side floored, B3), nearest rank (`percentile_disc`)
q4_reschedules|all|`sequence`|bookings

- engine: sql `sql/q*.sql` (`engine_sql`, Python + psycopg) · go `agg -engine parquet` · pyspark `engine_pyspark`, DataFrame API · connect `agg -engine connect -remote sc://H:P`, Spark SQL.
- cmd: `python -m calendex_analytics.generate|load_pg|engine_sql|engine_pyspark` (in `python/`); `go/cmd/agg`.
- cmd: `connect.sh start|stop|run CMD` (sets `SPARK_REMOTE`); `run.sh [1m|10m|100m…]` → `results/<date>/`.
- file: `fixtures/tiny.json` (DST & month edges) → `tiny.parquet`; `fixtures/expected.json` hand-worked.

## §V INVARIANTS

V1: ∀ engine: answer on tiny = `fixtures/expected.json`, byte-equal (gate `analytics-pytest`, `analytics-go-test`).
V2: 1 canonical answer text ∀ engine: keys q1–q4 in order, rows sorted, cells int | `YYYY-MM`.
V3: generator deterministic: rows & seed → same sha256 (pinned in test); batch b seeded `[seed, b]` ∴ 1m ⊂ 10m.
V4: `run.sh` checks ∀ engine answer byte-equal per size; mismatch → exit 1, kept in `answers/`.
V5: ∀ JVM started by gate, test or `run.sh` stopped on exit, interrupt incl. (stop trapped before start); Spark files ⊥ in cwd.
V7: `run.sh` wall & CPU = `/usr/bin/time` of command (+ unwaited tree's last sample) + long-lived pids' delta.
V6: Connect server = PySpark's Spark (4.1.1), tested w/ Go client by `analytics-go-test`; paths sent absolute.

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M1 | 4 engines, parity | T1, T2, T3, T4 | V1 green ∀ engine; smoke 1m equal |
| M2 | timed runs | T5 | `results/<date>/` 1m & 10m, quiet machine |

id|status|task|cites
T1|x|generator, PG loader, tiny fixture & hand-worked answer|V1,V3,C3
T2|x|engines sql, go, pyspark, connect; gate rows, mirror tests|V1,V2,C4
T3|x|`connect.sh`: local Connect server 4.1.1, free port, stop|V5,C2
T4|x|`run.sh`: timings, parity per size; smoke 1m|V4,C5
T5|.|full runs 1m, 10m (100m iff disk) on quiet machine|C5

## §B BUGS

id|date|cause|fix
B1|2026-11-29|Spark 4.0.1 Connect (grpc-java 1.67.1) refused ~1 in 4 Go client requests (grpc-go 1.75, 1.85): `Encountered end-of-stream mid-frame` ∴ 0/10 runs; 4.1.1 (grpc-java 1.76.0) 10/10|V6
B2|2026-11-29|relative path over Connect resolved in server cwd ∴ PATH_NOT_FOUND; `agg` sends absolute|V6
B3|2026-11-29|q3: SQL floored the difference, others each side ∴ sub-second `created_at` → 1 s apart; tiny row 14 pins it|V1
B4|2026-11-29|stop trapped after Connect start ∴ Ctrl-C during boot leaked JVM|V5
B5|2026-11-29|CPU = last ps sample ∴ undercount (Go 1m: 0.25 s)|V7
