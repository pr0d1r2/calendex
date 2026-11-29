# Booking

The booking feature lets a booker take a free slot, then cancel or move it through a secret link, and gives the owner a list of bookings at `/admin` (root §I). Its central promise is root V2: no double booking, even when 50 people POST the same slot at the same moment. That promise rests on three layers: a re-check of busy times on every POST (booking V2 in each build, root V5), an `EXCLUDE USING gist` constraint in PostgreSQL, and per-day advisory locks plus a deadlock retry that turn a race into exactly one 303 and 49 409s (root V2, root B7, root B8). Tokens are random and only their SHA-256 is stored (root V9); the calendar event and the mail follow the commit in a job (root V6). The node specs are `rails/packs/booking/SPEC.md`, `phoenix/lib/booking/SPEC.md` and `go/internal/booking/SPEC.md`; the binding readings are in `rails/packs/booking/README.md`.

## Side by side

| concern | rails | phoenix | go (chi) | go-fiber |
|---|---|---|---|---|
| table and constraint | `t.exclusion_constraint` in `rails/db/migrate/20261125210458_create_bookings.rb` | raw `execute("ALTER TABLE bookings ADD CONSTRAINT bookings_no_overlap EXCLUDE ...")` in `phoenix/priv/repo/migrations/20261126100000_create_bookings.exs` (Ecto has no `EXCLUDE` DDL) | `CONSTRAINT bookings_no_overlap EXCLUDE USING gist` in `go/db/migrations/00007_create_bookings.sql` | same as go |
| record | ActiveRecord `Booking::Booking` (`rails/packs/booking/app/models/booking/booking.rb`) | Ecto schema `Calendex.Booking.Record` (`record.ex`); queries in `Calendex.Booking.Bookings` (`bookings.ex`) | unexported `record` struct (`booking.go`); SQL in `go/internal/booking/queries/bookings.sql` | same as go |
| POST fields | ActiveModel form `Booking::Request` (`request.rb`) | struct `Calendex.Booking.Request` with `check/2` returning `{:ok, _}` or `{:error, reasons}` (`request.ex`) | `readRequest` and `request.refusals` (`request.go`) | same as go |
| POST handler | `Booking::BookingsController#create` → `place` | `Calendex.Booking.Web.BookingController.create/2` → `Calendex.Booking.Booker.place/3` (`booker.ex`) | `(*site).create` in `booker.go` | same handler; route `/{slug:[a-z0-9-]+}/bookings` rewritten for Fiber by `fiberPath` in `go/internal/web/fiberweb/mount.go` |
| re-check busy on POST (booking V2, root V5) | `Booking::Openings#free?` recomputes the local day's slots, Google asked | `Calendex.Booking.Openings.free?/2` | `(*Booking).free` in `openings.go` | same as go |
| Google down on POST (root V5) | `rescue_from Calendar::Error, with: :unreachable` → 503 (`page_controller.rb`) | `Openings.free?/2` answers `{:error, _}`, the private `free/2` in `Booker` turns it into `{:error, :google}`, and `Calendex.Booking.Web.Pages.problem/2` answers 503 | `placeable` checks `errors.Is(err, calendar.ErrGoogle)` → 503 | same as go |
| day locks (root V2, root B8) | `Booking::Booking::LOCK_SQL`, `.locked`, `.lock_days`, `.days` | `Bookings.lock_days/1` and `days/1` with `@lock_sql` | sqlc query `LockBookingDay`; `lockDays` and `lockDates` in `booker.go` | same as go |
| transaction | `transaction { ... }` inside `.locked` | `Repo.transact/1` inside `Calendex.Booking.Commit.run/2` | `(*Booking).inTx` → `once`: `Begin`, `defer Rollback`, `Commit` | same as go |
| exclusion violation → 409 | `rescue_from ActiveRecord::ExclusionViolation, with: :taken` | `exclusion_constraint(:start_at, name: :bookings_no_overlap)` in `Record.checked`, mapped to `{:error, :taken}` by `taken/1` | `taken(err)`: `pgconn.PgError` code `23P01` (`routes.go`) | same as go |
| deadlock 40P01 → retry ≤ 3 → 409 | `.retrying` rescues `ActiveRecord::Deadlocked`; `rescue_from ActiveRecord::Deadlocked, with: :taken` | `Commit.run/2` rescues `Postgrex.Error` with `:deadlock_detected` | `inTx` loops `deadlockTries` times while `deadlocked(err)`; `taken` also accepts `40P01` | same as go |
| job enqueue (root V6) | inside the transaction: `Booking#notice` (`NoticeJob.perform_later`) in `book!`, `move_to` and `cancel`; Solid Queue shares the connection | inside the transaction: `Oban.insert(NoticeJob.job(...))` | inside the transaction: `jobs.InsertTx` in `(*site).enqueue` | same as go |
| notice job | `Booking::NoticeJob` (`app/jobs/booking/notice_job.rb`), `retry_on Calendar::Error, attempts: 5` | `Calendex.Booking.NoticeJob` (`notice_job.ex`), `max_attempts: 5`, `backoff/1` | `noticeWorker` (`job.go`), `MaxAttempts`, `NextRetry` | same as go |
| token (root V9) | `Booking::Token.generate`, `.digest`, `.seal` (`token.rb`) | `Calendex.Booking.Token.generate/0`, `digest/1`, `seal/1` (`token.ex`) | `newToken`, `digest`, `sealer.seal` (`token.go`) | same as go |
| `/b/:token` guard (404, 410) | `Booking::TokenController#find_booking` | plug `Calendex.Booking.Web.FindBooking` | `(*site).booking` in `manage.go` | same as go |
| cancel | `Booking::CancellationsController#create` → `Booking#cancel`: `with_lock` (row lock), then `update!` | `Booker.cancel/3` → `Bookings.cancel/2`: one `update_all` `WHERE cancelled_at IS NULL` | `(*site).cancel` → sqlc `CancelBooking` (`UPDATE .. WHERE id = @id AND cancelled_at IS NULL`, `:execrows`) | same as go |
| reschedule | `Booking::ReschedulesController#create` → `Booking#move_to` (locks old and new days), then `.movable` (`active.lock.find_by`, `cancelled_at IS NULL`) | `Booker.reschedule/5` → `move/3` → `Record.move/2` | `(*site).reschedule` → `move` → sqlc `MoveBooking` (`WHERE .. AND cancelled_at IS NULL`) | same as go |
| admin list | `Booking::Admin::BookingsController#index`: `where(end_at: since..).order(:start_at).limit(500)` | `Calendex.Booking.Web.AdminController.index/2` → `Bookings.ending_since/2` | `(*site).admin` (`admin.go`) → sqlc `AdminBookings`; templ `bookingsPage` | same as go |
| 50-way race test | `bookings_controller_spec.rb`, "50 concurrent POSTs for one slot (.:V2)": threads with `ActionDispatch::Integration::Session` | `Calendex.Booking.BookerRaceTest` in `phoenix/test/booking/booker_test.exs`: 50 `Task`s calling `Booker.place/3` | `TestFiftyConcurrentPOSTsForOneSlotGiveOne303AndFortyNine409` in `booker_test.go`: 50 goroutines over real HTTP | over real HTTP: `bench/run-race.sh go-fiber` runs `bench/race.js` |
| real 40P01 in a test | "PostgreSQL breaking an exclusion-check deadlock" in `booking_spec.rb`: two threads cross-insert | forged `%Postgrex.Error{postgres: %{code: :deadlock_detected}}` in `commit_test.exs` | `TestInTxRunsADeadlockedChangeAgainAtMostThreeTimes` in `booker_test.go` | same as go |

## Rails → phoenix

- Rails rescues exceptions at the controller (`rescue_from`). Ecto prefers return values: the changeset declares which constraint it expects, and a violation comes back as `{:error, changeset}` instead of an exception (`phoenix/lib/booking/record.ex`, `taken/1`):

  ```elixir
    # The exclusion constraint's refusal is "taken"; anything else is a bug.
    defp taken(changeset) do
      case changeset.errors do
        [start_at: {_message, [constraint: :exclusion, constraint_name: _name]}] ->
          {:error, :taken}

        _invalid ->
          raise Ecto.InvalidChangesetError, action: changeset.action, changeset: changeset
      end
    end
  ```

- A deadlock is not a constraint, so Postgrex raises. Phoenix rescues it in one place, a small retry wrapper around `Repo.transact/1`. Compare Rails' `retry` keyword inside `rescue` with Elixir's recursion (`phoenix/lib/booking/commit.ex`, `run/2`):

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

- `ActiveRecord::Base.transaction do ... end` maps to `Repo.transact(fn -> ... end)`, and `with` chains the steps. The first non-matching result (`{:error, :taken}`) leaves the `with` and rolls back. The Oban job goes into the same transaction, so a refused booking queues nothing (`phoenix/lib/booking/booker.ex`, `book/3`):

  ```elixir
      Commit.run(fn ->
        Bookings.lock_days([padded])

        with {:ok, booking, token} <- Record.book(offering, start_at, fields),
             {:ok, _job} <- Oban.insert(NoticeJob.job(booking.id, "confirmation", token)) do
          {:ok, {booking, token}}
        end
      end)
  ```

- Rails' `with_lock { !cancelled? && update!(...) }` (a `SELECT .. FOR UPDATE` and then an UPDATE) becomes one conditional UPDATE whose row count says who won (`phoenix/lib/booking/bookings.ex`, `cancel/2`):

  ```elixir
    def cancel(%Record{id: id}, now) do
      query = from(b in Record, where: b.id == ^id and is_nil(b.cancelled_at))
      {count, _rows} = Repo.update_all(query, set: [cancelled_at: now, updated_at: now])
      count == 1
    end
  ```

- Rails tests run each example in a rolled-back transaction. Ecto's SQL Sandbox does the same per test process and lets `async: true` tests run in parallel against one database. For a real race the test must leave the sandbox, as `self.use_transactional_tests = false` does in RSpec (`phoenix/test/booking/booker_test.exs`, `Calendex.Booking.BookerRaceTest`):

  ```elixir
          Task.async(fn ->
            Sandbox.unboxed_run(Repo, fn -> Booker.place(offering, Request.new(params), now) end)
          end)
        end)
        |> Task.await_many(30_000)

      assert Enum.frequencies_by(results, &elem(&1, 0)) == %{ok: 1, error: 49}
  ```

- The slot page is a LiveView (`Calendex.Booking.Web.SlotLive`), but the booking itself stays a plain HTTP POST: the slot button submits to the LiveView, which sets `phx-trigger-action` so the browser posts `#booking-form` normally. That keeps root V1 (the same POST in every build) intact.

## Rails → go

- An AR scope or `create!` becomes a named SQL statement that sqlc turns into a typed Go method. The day lock is one such query, the same SQL as Rails' `LOCK_SQL` (`go/internal/booking/queries/bookings.sql`, `LockBookingDay`):

  ```sql
  -- name: LockBookingDay :exec
  -- Takes the transaction's advisory lock of one UTC date ('YYYY-MM-DD')
  -- a write's padded range touches, the same SQL in every build (root V2,
  -- root B8, booking B3): an insert or a move runs it first, once per
  -- date, ascending.
  SELECT pg_advisory_xact_lock(hashtext('calendex:booking:' || sqlc.arg(day)::text));
  ```

- Rails maps PostgreSQL errors to exception classes (`ExclusionViolation`, `Deadlocked`). Go hands you a `*pgconn.PgError` and you read its SQLSTATE yourself with `errors.As` (`go/internal/booking/routes.go`, `taken`):

  ```go
  func taken(err error) bool {
      var pgErr *pgconn.PgError

      return errors.As(err, &pgErr) && (pgErr.Code == exclusionViolation || pgErr.Code == deadlockDetected)
  }
  ```

- There is no `transaction do` block. `inTx` takes a closure, and the retry is a plain loop rather than `retry` (`go/internal/booking/booker.go`, `inTx`):

  ```go
  func (b *Booking) inTx(ctx context.Context, fn func(context.Context, pgx.Tx) error) error {
      var err error

      for range deadlockTries {
          err = b.once(ctx, fn)
          if !deadlocked(err) {
              break
          }
      }

      return err
  }
  ```

- `once` shows the idiom that replaces `ensure`: `defer func() { _ = tx.Rollback(ctx) }()` runs on every return, and after a successful `Commit` the rollback is a no-op.
- A cancel or move that loses a race is a row count, not an exception. sqlc's `:execrows` returns how many rows the UPDATE touched (`go/internal/booking/queries/bookings.sql`, `MoveBooking`):

  ```sql
  UPDATE bookings
  SET start_at = sqlc.arg(start_at)::timestamp,
  end_at = sqlc.arg(start_at)::timestamp + (end_at - start_at),
  sequence = sequence + 1,
  updated_at = @now
  WHERE id = @id AND cancelled_at IS NULL;
  ```

- The race test forces the worst case. A hook on the fake calendar makes all 50 goroutines wait until every one has passed the busy re-check, so only the database can settle it (`go/internal/booking/booker_test.go`):

  ```go
      var gate sync.WaitGroup

      gate.Add(racers)

      w.cal.onBusy = func() { gate.Done(); gate.Wait() }

      codes := make(chan int, racers)

      for i := range racers {
          go func() { codes <- b.raw(bookForm(at(9, 0), "racer"+strconv.Itoa(i)+"@example.com")) }()
      }
  ```

- `perform_later` maps to River's `InsertTx`, which takes the open transaction, so the job commits or rolls back with the booking (`(*site).enqueue`).

## Rails → go-fiber

- Booking logic is shared. What differs is routing. chi accepts `{slug:[a-z0-9-]+}` directly. Fiber needs `:slug<regex(...)>`, and `fiberPath` translates the pattern and anchors it at both ends, as chi does (`go/internal/web/fiberweb/mount.go`, `fiberPath`):

  ```go
          name, expr, constrained := strings.Cut(pattern[start+1:end], ":")
          out.WriteString(":" + name)

          if constrained {
              out.WriteString("<regex(^" + expr + "$)>")
          }
  ```

- Fiber routes in registration order where chi prefers static segments, so `routes` in `mount.go` registers routes with fewer parameters first. Without that, `/admin` could be swallowed by `/{slug}`. Go booking V5 and `TestRoutesPutStaticPathsBeforeParameters` in `mount_test.go` guard it.
- `go/internal/web/README.md` lists one difference that matters for the race: when a client disconnects, net/http cancels the request context, but fasthttp's context is never cancelled, so on Fiber the booking transaction always runs to its end. No test exercises this.
- Prefork is off (go C6). With prefork, each child process would have its own pgx pool and River client, which breaks the one-pool rule (root C8). The race still runs through one PostgreSQL, so correctness would hold, but the pool numbers would not.

## What differs and why

- **The race was found three times, and only over real HTTP.** Rails booking B2, Phoenix booking B2 and Go booking B1 (all 2026-11-22) record the same failure: 1 × 303 and 49 × 500, because two overlapping inserts each wait on the other's uncommitted row in the exclusion check and PostgreSQL aborts one with 40P01, not 23P01. Root B7 notes the in-process test passed because the test pool serialised the requests. The lesson, recorded in `bench/learnings.md` and `bench/parity.md`: a race test needs real parallelism, and in Rails at least two Puma workers.
- **Retry alone was too slow (root B8).** Each deadlock costs `deadlock_timeout` (1 s) before PostgreSQL breaks it. Under 50 racers the retries exhausted the pool: 0 wins and 60 s timeouts in 2 of 7 Go runs, and a flaky Phoenix test. The fix, now root V2, is the same `pg_advisory_xact_lock` per UTC date in every build, taken ascending so two writers never wait on each other in opposite order. The exclusion constraint still guards and the 40P01 retry stays as a backstop.
- **Go tried a global lock first.** Go booking B1 added one advisory lock for every booking write. B2 removed it because no other build had it (root C4: no mechanism one build lacks). Root B8 then brought a per-day lock to all three. The design converged on the narrower lock that all stacks could share, and the root spec, not one build, owns it.
- **Where the job is enqueued.** All three insert the notice job in the booking's transaction, so every committed booking has its job and a refused one has none (root V6). Until 2026-11-29 Rails called `perform_later` after the commit, so a crash between the two would have left a booking without its confirmation (rails booking B6). The fix needed no config change: Solid Queue has no `connects_to` here, so its insert runs on the app's connection, inside the open transaction.
- **Cancel and move.** Rails cancels with a row lock (`with_lock`). Phoenix and Go use one conditional UPDATE and read the row count, a pattern `bench/learnings.md` also records for auth's single-use token. For a move, Go's `MoveBooking` has `AND cancelled_at IS NULL`: a booking cancelled between the page's checks and the move is not moved (`go/internal/booking/README.md`). Until 2026-11-29 Rails and Phoenix moved by id and would have moved it. Both now re-read the row with the same guard under a row lock before the move: Rails with `Booking::Booking.movable` (rails booking B5), Phoenix with `Bookings.lock_active/1` (phoenix booking B5), because Ecto's update `filters` cannot express `IS NULL`. With no row locked, all three answer 303 `/b/:token`.
- **Test isolation shows different bugs.** Phoenix booking B1: async sandboxed tests in one database blocked each other on the exclusion constraint, so the factory gives each test process its own day. Rails and Go use a database per worker or per package and never saw it. Rails booking B4: the first advisory lock on a fresh connection made Rails look up PostgreSQL's `void` type between two locks, which broke a spec that counted statements, depending on test order; the spec now skips `SCHEMA` queries.
- **Admin list order.** Rails orders by `start_at` only; Phoenix and Go add `id` as a tie-breaker, so two bookings at the same start always list in the same order. Phoenix keeps the limit in `@limit 500`, Go hard-codes `LIMIT 500` in the SQL.
- **Stale reading (fixed).** `phoenix/lib/booking/README.md` said "Rails maps only `ExclusionViolation`" after Rails booking B2 had added the `Deadlocked` mapping and the retry; it now names both.

## Exercises

1. **Phoenix: a real 40P01 in a test.** `commit_test.exs` forges the deadlock error. Port the Rails spec "PostgreSQL breaking an exclusion-check deadlock" (`rails/packs/booking/spec/models/booking/booking_spec.rb`): two `Task`s under `Sandbox.unboxed_run`, each inserting one booking, waiting for the other, then inserting over the other's slot, without `lock_days`. Expect one `:ok` and one `Postgrex.Error` with `:deadlock_detected`. Put it in `phoenix/test/booking/record_test.exs`. `bench/parity.md` lists this as an open candidate.
2. **Phoenix: do not move a cancelled booking.** Make `Calendex.Booking.Record.move/2` update only active rows, as Go's `MoveBooking` does (for example `Repo.update_all` with `is_nil(b.cancelled_at)`, then reload). Touch `phoenix/lib/booking/record.ex` and `booker.ex` (`move/3`, so a zero-row move answers 303 back to `/b/:token`). Prove it in `phoenix/test/booking/booker_test.exs` by cancelling the record after `Booker.reschedule/5` has read it. (Done in phoenix booking B5, with a row lock instead of `update_all`; compare the two.)
3. **Go: the real-deadlock test.** Same as exercise 1, in Go: open two `pgx.Tx` on the test pool, cross-insert with `queries.InsertBooking`, and assert one `*pgconn.PgError` with code `40P01`. Put it in `go/internal/booking/booker_test.go` next to `TestInTxRunsADeadlockedChangeAgainAtMostThreeTimes`, and run `go test -race ./internal/booking` from `go/`.
4. **go-fiber: the race on both stacks.** Start both Go binaries (ports 3103 and 3104) and run `bench/run-race.sh go 5` and `bench/run-race.sh go-fiber 5`. Compare the `race 303=.. 409=.. other=..` lines and the `race_post_ms` trend. Then, on a scratch branch, remove the `lockDays` call from `(*site).book` in `go/internal/booking/booker.go` and run both again a few times. Root B8 recorded what to expect: deadlock chains that cost 1 s each, and in some runs no winner at all or 60 s timeouts. `TestABookingLocksItsDateFirstThenInserts` in `booker_test.go` is the unit test that will fail, as it should.
