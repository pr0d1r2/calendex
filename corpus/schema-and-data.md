# Schema and data access

Each build migrates its own PostgreSQL database from empty, and all builds arrive at the same product tables: same table and column names, types, defaults, checks, the `bookings_no_overlap` exclusion constraint and the indexes (root V12, root V2). Only the job-queue and migration-version tables differ, and they are exempt. Times are UTC `timestamp(6)` columns (root V4, root B6). Above the schema, every build reads and writes the same rows with a different tool: Active Record, Ecto, and sqlc-generated Go over pgx.

## Side by side

| concern | rails | phoenix | go (chi) | go-fiber |
|---|---|---|---|---|
| migrations | Active Record migrations, `rails/db/migrate/*.rb`, e.g. `CreateBookings` in `20261125210458_create_bookings.rb` | Ecto migrations, `phoenix/priv/repo/migrations/*.exs`, e.g. `Calendex.Repo.Migrations.CreateBookings` | goose SQL files `go/db/migrations/*.sql` (`-- +goose Up`), embedded as `db.Migrations` in `go/db/migrations.go` | same as go |
| running them | `bin/rails db:migrate` | `mix ecto.migrate` | `goose ... up` (CLI, see `bench/schema-check.sh`); tests use `goose.NewProvider` in `migrate`, `go/internal/testdb/testdb.go`; the server never migrates at boot | same as go |
| schema file | `rails/db/schema.rb`, Ruby DSL dumped by Active Record | `phoenix/priv/repo/structure.sql`, `mix ecto.dump` (pg_dump) | `go/db/schema.sql`, `pg_dump --schema-only` | same as go |
| schema-from-empty gate | `rails-schema` row in `.pklith`: migrate, diff against `db/schema.rb` | `phoenix-schema`: migrate, `mix ecto.dump`, diff | `go-schema`: goose up, `pg_dump`, diff; `sqlc-diff` keeps generated code in step | same as go |
| cross-build compare (root V12) | the reference shape in `bench/schema-check.sh` | diffed against rails by `bench/schema-check.sh` and `bench/schema-shape.sql` | diffed against rails the same way | same database as go |
| version and queue tables (exempt) | `schema_migrations`, `ar_internal_metadata`, `solid_queue_*` | `schema_migrations`, `oban_jobs`, `oban_peers` | `goose_db_version`, `river_*` | same as go |
| exclusion constraint | `t.exclusion_constraint(..., using: :gist, where: ...)` in the migration | raw `execute("ALTER TABLE bookings ADD CONSTRAINT bookings_no_overlap EXCLUDE ...")`, since Ecto has no EXCLUDE DDL | inline in `CREATE TABLE bookings` | same as go |
| timestamps | `t.timestamps`, `timestamp(6)` by default, set by Active Record | `timestamps(inserted_at: :created_at, precision: 6)`, set by Ecto | plain `timestamp(6) without time zone` columns, written by each query with `@now` | same as go |
| row model | `Booking::Booking < ApplicationRecord` (`rails/packs/booking/app/models/booking/booking.rb`) | `Calendex.Booking.Record`, `use Ecto.Schema` (`phoenix/lib/booking/record.ex`) through `Calendex.Repo` | generated `queries.Booking` (`go/internal/booking/queries/models.go`) and `*queries.Queries` methods (`bookings.sql.go`) from `bookings.sql` | same as go |
| query code | scopes and `find_by` (`active`, `near`, `with_token`) | `Ecto.Query` and `Repo` calls in `Calendex.Booking.Bookings` | annotated SQL (`-- name: InsertBooking :one`) compiled by sqlc, configured in `go/sqlc.yaml` | same as go |
| validation | `validates` in the model; form object `Booking::Request` | changeset `checked/1` in `Calendex.Booking.Record`; `Calendex.Booking.Request` | `request.refusals` in `go/internal/booking/request.go`; the database checks the rest | same as go |
| constraint → 409 | `rescue_from ::ActiveRecord::ExclusionViolation` in `Booking::PageController` | `exclusion_constraint(:start_at, name: :bookings_no_overlap)`, mapped to `{:error, :taken}` by `taken/1` | `taken(err)` reads `pgconn.PgError.Code` (`go/internal/booking/routes.go`) | same as go |
| transaction and deadlock retry | `Booking::Booking.locked`, `retrying` (rescues `ActiveRecord::Deadlocked`) | `Calendex.Booking.Commit.run/2` around `Repo.transact/1` (rescues `Postgrex.Error` `:deadlock_detected`) | `(*Booking).inTx` and `once` over `pgx.Tx` | same as go |
| advisory day locks | `LOCK_SQL` sent by `lock_days` via `connection.select_value` | `Calendex.Booking.Bookings.lock_days/1` | sqlc `LockBookingDay`, called by `lockDays` | same as go |
| `interval` buffers | Active Record `interval` attribute | custom Ecto type `Calendex.Booking.Minutes` (`phoenix/lib/booking/minutes.ex`) | written with `make_interval(mins => ...)`, read back as padded times, so no interval type in use | same as go |
| connection pool | `max_connections: RAILS_MAX_THREADS` (3) per Puma worker, `rails/config/database.yml` | `pool_size` = `System.schedulers_online()` in prod, `phoenix/config/runtime.exs` | `pgxpool.New` in `serve` (`go/internal/app/app.go`), size from `pool_max_conns` in `DATABASE_URL` (`bench/run.sh` sets the core count) | same as go; one pool, as prefork is off |
| jobs on the pool | Solid Queue tables in the same DB | Oban `repo: Calendex.Repo`, the app's pool | `riverpgxv5.New(pool)`, the app's pool | same as go |
| test isolation | a database per parallel_tests worker (`TEST_ENV_NUMBER` in `rails/config/database.yml`) | Ecto SQL Sandbox, `async: true` (`phoenix/test/support/data_case.ex`) | a template DB per worker, cloned per package (`testdb.Pool`), plus a pgx query tracer `testdb.Counter` | same as go |

## Rails → Phoenix

- `create_table` and `t.datetime` become `create table` and `add`. Rails gives `timestamp(6)` by default and Ecto does not, so precision is spelled out on every timestamp (phoenix B2). `phoenix/priv/repo/migrations/20261126100000_create_bookings.exs`:

  ```elixir
  add :start_at, :utc_datetime_usec,
    precision: 6,
    null: false,
    comment: "Meeting start, UTC (.:V4)"
  ```

- Where Ecto's migration DSL stops, you drop to SQL and give the reverse statement yourself:

  ```elixir
  execute(
    """
    ALTER TABLE bookings ADD CONSTRAINT bookings_no_overlap
    EXCLUDE USING gist (tsrange(start_at - buffer_before, end_at + buffer_after) WITH &&)
    WHERE (cancelled_at IS NULL)
    """,
    "ALTER TABLE bookings DROP CONSTRAINT bookings_no_overlap"
  )
  ```

- An Active Record model infers its columns from the database. An Ecto schema declares them, and the struct is plain data with no `save`. `phoenix/lib/booking/record.ex`:

  ```elixir
  schema "bookings" do
    field :event_type_id, :integer
    field :start_at, :utc_datetime
    field :end_at, :utc_datetime
    field :buffer_before, Minutes, default: 0
    field :buffer_after, Minutes, default: 0
  ```

- `validates` on the class becomes a changeset pipeline that you run per write. Declaring the constraint by name turns PostgreSQL's 23P01 into a changeset error instead of an exception:

  ```elixir
  defp checked(changeset) do
    changeset
    |> validate_required([:event_type_id, :start_at, :end_at, :token_sha256 | @texts])
    |> validate_length(:name, max: 255)
    |> validate_length(:email, max: 255)
    |> validate_number(:sequence, greater_than_or_equal_to: 0)
    |> exclusion_constraint(:start_at, name: :bookings_no_overlap)
  end
  ```

- `rescue ActiveRecord::Deadlocked` then `retry` becomes a recursive function that rescues the driver error and calls itself with one try fewer. `phoenix/lib/booking/commit.ex`:

  ```elixir
  def run(fun, tries \\ @tries) do
    Repo.transact(fun)
  rescue
    error in Postgrex.Error ->
      case {error.postgres, tries} do
        {%{code: :deadlock_detected}, 1} -> {:error, :taken}
        {%{code: :deadlock_detected}, _more} -> run(fun, tries - 1)
        _other -> reraise error, __STACKTRACE__
      end
  end
  ```

- The database.yml pool becomes runtime config, sized to the BEAM's schedulers (root C8):

  ```elixir
  pool_size =
    "POOL_SIZE"
    |> System.get_env("#{System.schedulers_online()}")
    |> String.to_integer()
  ```

## Rails → Go

- A migration is plain PostgreSQL DDL with goose markers. Nothing generates SQL for you, so the file reads like the `structure.sql` a Rails app would dump. `go/db/migrations/00007_create_bookings.sql`:

  ```sql
  -- +goose Up
  ```

  ```sql
  CONSTRAINT bookings_no_overlap EXCLUDE USING gist (
    tsrange(start_at - buffer_before, end_at + buffer_after) WITH &&
  ) WHERE (cancelled_at IS NULL)
  ```

- Instead of a model with methods, you write SQL with a name and a result arity, and sqlc type-checks it against the migrations and generates the Go method. `go/internal/booking/queries/bookings.sql`:

  ```sql
  -- name: SetEvent :exec
  -- Keeps the inserted Google event's id and Meet link (.:V6).
  UPDATE bookings
  SET google_event_id = sqlc.arg(google_event_id)::text,
  meet_url = nullif(sqlc.arg(meet_url)::text, ''),
  updated_at = @now
  WHERE id = @id;
  ```

  The generated method in `bookings.sql.go`:

  ```go
  func (q *Queries) SetEvent(ctx context.Context, arg SetEventParams) error {
  ```

- Active Record's automatic `updated_at` is gone. The query above sets it from a `Now` parameter, and the caller passes `b.now().UTC()`, an injectable clock.
- Rails' "a `datetime` is a `Time` in UTC" becomes an explicit type override in `go/sqlc.yaml`, since the columns are `timestamp without time zone`:

  ```yaml
  overrides:
    - db_type: pg_catalog.timestamp
      go_type: time.Time
    - db_type: pg_catalog.timestamp
      go_type: { type: time.Time, pointer: true }
      nullable: true
  ```

- `transaction do ... end` becomes `Begin`, a deferred `Rollback` (a no-op after `Commit`) and `Commit`. `go/internal/booking/booker.go`:

  ```go
  tx, err := b.db.Begin(ctx)
  if err != nil {
      return fmt.Errorf("booking: begin: %w", err)
  }

  defer func() { _ = tx.Rollback(ctx) }() // after Commit, a no-op.

  err = fn(ctx, tx)
  ```

- `rescue_from ExclusionViolation` becomes checking the PostgreSQL error code on the returned error:

  ```go
  func taken(err error) bool {
      var pgErr *pgconn.PgError

      return errors.As(err, &pgErr) && (pgErr.Code == exclusionViolation || pgErr.Code == deadlockDetected)
  }
  ```

- The pool is one value created at boot and handed to every node, River included (`go/internal/app/app.go`):

  ```go
  pool, err := pgxpool.New(ctx, getenv("DATABASE_URL"))
  ```

## Rails → go-fiber

- go-fiber shares the go build's migrations, schema, sqlc code and pool unchanged. It also uses the same database (`bench/schema-check.sh` checks rails, phoenix and go only). The one data-relevant engine difference is cancellation. Under net/http, a client that disconnects cancels the request context, and pgx aborts the query. fasthttp never cancels, so a Fiber handler's queries run to the end (`go/internal/web/README.md`):

  ```text
  - A client that disconnects: net/http cancels the request's context;
    fasthttp's is never cancelled, so the handler runs to its end.
  ```

## What differs and why

- **Source of truth.** Rails treats `db/schema.rb` as the loadable truth and migrations as history. Phoenix and Go keep the migrations as the truth and `structure.sql` or `schema.sql` as a golden dump. All three gates migrate an empty database and diff the result against the committed file (`rails-schema`, `phoenix-schema`, `go-schema`), so a hand-edited dump cannot drift. Rails B2 and B3 were the gate itself loading a leftover dump, and a checker rewriting `schema.rb` mid-diff, both fixed in `.pklith`.
- **The cross-build check compares the catalog, not the source.** `bench/schema-shape.sql` reads `pg_catalog` (types with modifiers, defaults, `pg_get_constraintdef`, index definitions). That is why Go's `CHECK (duration_min BETWEEN 5 AND 480)` matches Rails' `duration_min >= 5 AND duration_min <= 480`: PostgreSQL stores both as `((duration_min >= 5) AND (duration_min <= 480))`.
- **The bug that made the check real:** phoenix B2. 18 Ecto timestamp columns were created as `timestamp` where Rails and Go have `timestamp(6)`, which broke root V12. The fix was `precision: 6` on every `add` and `timestamps` and a regenerated `structure.sql`. Framework defaults leak into the schema.
- **Root B6, found once and copied twice.** An exclusion index on `tstzrange(timestamptz - interval)` is refused because the expression is not IMMUTABLE. So every build stores UTC in `timestamp` columns and uses `tsrange`. Each build's bookings migration carries that reason in a comment.
- **Where the race is caught.** All three rely on the same constraint, `bookings_no_overlap`, plus the same advisory day locks (root V2, root B8). They surface the refusal differently: Rails raises and rescues at the controller, Ecto returns `{:error, changeset}`, and Go returns an error whose code you inspect. Root B7 (49 × 500 under a real HTTP race) happened in every build, because the deadlock code 40P01 was not mapped to "taken". In-process tests passed because the pool serialised the writers.
- **Test-order bug in Rails (rails booking B4).** The first advisory lock on a fresh connection made Rails look up the `void` type (OID 2278) between two lock statements, so a spec that recorded SQL failed depending on test order. The spec now skips `SCHEMA` queries. Active Record runs catalog queries you did not write. sqlc and Ecto do not.
- **Pools and concurrency (root C8).** Rails runs 10 processes × 3 connections. Phoenix and Go run one process with a pool equal to the core count (10 on the bench machine). In Phoenix and Go the job workers draw from that same pool. Phoenix sheds requests from its pool queue above 3200/s, while Rails queues them into its p95 (`bench/results/2026-11-29/verdict.md`).
- **No foreign key from `bookings` to `event_types` in any build.** The Rails booking README chose this, and the others copied it (column comment "no foreign key, see booking README"). Equal shape includes equal omissions.

## Exercises

1. **Add one column in three builds.** Add a nullable `bookings.notes` (`character varying`) with a comment. In Phoenix, write a new migration under `phoenix/priv/repo/migrations/`, add the field to `Calendex.Booking.Record`, and regenerate `structure.sql` with `mix ecto.dump`. In Go, write `go/db/migrations/00008_add_booking_notes.sql`, regenerate `go/db/schema.sql` with `pg_dump`, and run `sqlc generate`. Add the matching Rails migration too, so root V12 holds. Proof: `bench/schema-check.sh` exits 0, and the `rails-schema`, `phoenix-schema`, `go-schema` and `sqlc-diff` gate rows pass.
2. **Write a sqlc query from scratch.** Add `-- name: CountActiveBookings :one` to `go/internal/booking/queries/bookings.sql` (`SELECT count(*) FROM bookings WHERE cancelled_at IS NULL`), run `sqlc generate`, and use it from a small method on `*Booking`. Proof: a new test in `go/internal/booking/booking_test.go` against `testdb.Pool` that checks the count and uses `testdb.Counter` to assert exactly one query was sent.
3. **Close a validation gap in Ecto.** Rails validates `token_sha256` with `length: { is: 64 }` and `uniqueness: true`. Phoenix's `checked/1` only requires it. Add `validate_length(:token_sha256, is: 64)` and `unique_constraint(:token_sha256, name: :index_bookings_on_token_sha256)` to `Calendex.Booking.Record`. Proof: new cases in `phoenix/test/booking/record_test.exs` for a short digest and a duplicate. Note that `taken/1` now has to tell a unique violation apart from an exclusion one. (Done in phoenix booking B6: a duplicate digest raises, only the exclusion is `:taken`.)
