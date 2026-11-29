# Jobs and reminders

A booking commits first. A background job then inserts the owner's calendar event (with a Meet link) at the fake Google and only afterwards mails the confirmation to booker and owner. If the insert keeps failing, the job tries at most 5 times with exponential backoff and then confirms without a Meet link, telling the owner (root V6). A second job mails a reminder 24 h before the start, unless the booking was cancelled or made less than 24 h ahead, and a reschedule moves it (root V8). Every build keeps its job queue in its one PostgreSQL database (root C1). Those queue tables are exempt from the cross-build schema compare (root V12).

## Side by side

| concern | rails | phoenix | go (chi) | go-fiber |
|---|---|---|---|---|
| queue library | Solid Queue: `config.active_job.queue_adapter = :solid_queue` in `rails/config/environments/production.rb`, `rails/config/queue.yml` | Oban: `config :calendex, Oban` in `phoenix/config/config.exs`, child of `Calendex.Application.start/2` | River: `river.NewClient` in `Wire`, `go/internal/app/app.go` | same as go |
| queue tables in the app DB | `rails/db/migrate/20261125000000_create_solid_queue_tables.rb` | `phoenix/priv/repo/migrations/20261125000000_add_oban_jobs_table.exs` (`Oban.Migration.up(version: 14)`) | `go/db/migrations/00001_river.sql`, SQL from `river migrate-get` | same as go |
| where workers run | inside Puma (`plugin :solid_queue` in `rails/config/puma.rb` when `SOLID_QUEUE_IN_PUMA`), or `rails/bin/jobs` | the same BEAM node, under the app supervisor | the same process: `built.Jobs.Start` in `serve`, stopped in `serveUntilDone` (`go/internal/app/app.go`) | same as go; one process because prefork is off |
| concurrency | one worker, 3 threads over all queues (`queues: "*"`) | 3 per queue (`queues: [auth_magic_link: 3, booking_notice: 3, reminder: 3]`) | `queues` map: `magicLinkJobs` 2, `noticeJobs` 5, `reminderJobs` 2 | same as go |
| job definition | `Booking::NoticeJob < ApplicationJob`, `queue_as :booking_notice` (`rails/packs/booking/app/jobs/booking/notice_job.rb`) | `Calendex.Booking.NoticeJob`, `use Oban.Worker` (`phoenix/lib/booking/notice_job.ex`) | `NoticeArgs` (`Kind`, `InsertOpts`) plus `noticeWorker.Work` (`go/internal/booking/job.go`) | same as go |
| enqueue the event insert | `perform_later` inside the booking's transaction, in `Booking::Booking.book!` via `Booking#notice` | `Oban.insert` inside the booking's transaction, in `book` and `move` of `Calendex.Booking.Booker` via `Calendex.Booking.Commit.run/2` | `InsertTx` inside the transaction, `(*site).enqueue` in `go/internal/booking/booker.go` | same as go |
| retries and backoff | `retry_on ::Calendar::Error, attempts: 5, wait: ->(executions) { 2**executions }`, block calls `notify` | `max_attempts: 5`, `backoff/1` from `@waits`, `settle/3` mails on the last attempt | `MaxAttempts: noticeAttempts`, `NextRetry`, attempt check in `Work` | same as go |
| confirmation after the job | `NoticeJob#notify` → `Mailing.deliver` | `notify/1` → `Calendex.Mail.deliver/2` | `(*Booking).notify` → `DeliverBooking` | same as go |
| calendar sync step | private `confirmation`, `reschedule`, `cancel` in `NoticeJob` | `Calendex.Booking.CalendarSync.sync/3`; one job of a booking at a time, oldest first, the others snoozed (`Calendex.Booking.Turn`, root V6) | `(*Booking).sync` | same as go |
| unrecoverable job | `ArgumentError` for an unknown kind | `raise` in the fallback `perform/1` clause | `river.JobCancel` in `(*Booking).due` | same as go |
| booking events | `Booking.announce` → `ActiveSupport::Notifications.instrument`, called by `Booking::Booking#queue_notice` inside the write's transaction (`rails/packs/booking/app/public/booking.rb`) | `Calendex.Booking.Events.announce/2` → each follower registered with `Calendex.Booking.follow/2`, inside the write's transaction (root V8) | `(*Booking).announce` calling each `Listener` (`go/internal/booking/booking.go`) | same as go |
| reminder scheduling | `Reminder.follow` and `Reminder.schedule`, `ReminderJob.set(wait_until:)` (`rails/packs/reminder/app/public/reminder.rb`) | `Calendex.Reminder.Follower.follow/0`, `Calendex.Reminder.Schedule.schedule/2`, `scheduled_at:` | `(*Reminder).Follow` and `Schedule`, `InsertOpts{ScheduledAt: sendAt}` (`go/internal/reminder/reminder.go`) | same as go |
| stale reminder | `Reminder::ReminderJob#current?`: active and same SEQUENCE; `perform` also skips a passed start | `current/2` with a pinned `^sequence` in `Calendex.Reminder.ReminderJob` | `worker.Work` compares `booked.Sequence` with `job.Args.Sequence` (`go/internal/reminder/job.go`) | same as go |
| uniqueness | none | Oban `unique` on `id` and `sequence`, any state, forever (root V8, `phoenix/lib/reminder/reminder_job.ex`) | none (no `UniqueOpts`) | same as go |
| reminder retries | Active Job default (none configured) | Oban default, `max_attempts` 20 | River default attempts | same as go |
| tests | `queue_adapter = :test` in `rails/config/environments/test.rb`, `travel_to` in `rails/packs/reminder/spec/public/reminder_spec.rb` | `testing: :manual` in `phoenix/config/test.exs`, `Oban.drain_queue(queue: :reminder, with_scheduled: true)` | a real River client on the test DB, `TestRiverRunsAQueuedReminderThroughTheRegisteredWorker` | same as go; `TestWireQueuesTheReminderWhenABookingCommits` lives in `go/cmd/calendex/main_test.go` |

## Rails → Phoenix

- `queue_as` and `retry_on ... attempts:` become options on `use Oban.Worker`. The wait between attempts is a callback, not a lambda passed to `retry_on`:

  ```elixir
  use Oban.Worker, queue: :booking_notice, max_attempts: 5
  ```

  ```elixir
  # Seconds to wait after attempt n: 2^n.
  @waits %{1 => 2, 2 => 4, 3 => 8, 4 => 16, 5 => 32}
  ```

- Rails' `retry_on` block (run once the attempts are used up) has no Oban twin. The job checks its own attempt number instead. Returning `{:error, _}` asks for a retry:

  ```elixir
  defp settle({:error, error}, %Oban.Job{attempt: attempt, max_attempts: max}, args) do
    case attempt < max do
      true -> {:error, error}
      false -> notify(args)
    end
  end
  ```

- `perform_later` after the commit becomes `Oban.insert` inside the same transaction. Oban writes the job through the same `Repo`, so the job and the row commit together or not at all. `phoenix/lib/booking/booker.ex`:

  ```elixir
  Commit.run(fn ->
    Bookings.lock_days([padded])

    with {:ok, booking, token} <- Record.book(offering, start_at, fields),
         {:ok, _job} <- Oban.insert(NoticeJob.job(booking.id, "confirmation", token)) do
      {:ok, {booking, token}}
    end
  end)
  ```

- Positional `perform(id, sequence)` arguments become a JSON map with string keys, and `set(wait_until:)` becomes `scheduled_at:`:

  ```elixir
  new(%{"id" => id, "sequence" => sequence}, scheduled_at: send_at)
  ```

- An `ActiveSupport::Notifications.subscribe` became a `:telemetry` handler until wave 28. `:telemetry` silently detaches a handler that raises, so the handler rescued and logged, and a failed reminder was lost. Now booking keeps its own followers and runs them inside the write's transaction (root V8); a follower's `{:error, _}` raises there and rolls the write back (`Calendex.Booking.Events`, `Calendex.Reminder.Follower`):

  ```elixir
  def follow, do: Booking.follow(@name, &__MODULE__.changed/2)

  def changed(kind, id) when kind in @followed, do: Schedule.schedule(id, DateTime.utc_now())
  def changed(_kind, _id), do: :none
  ```

- The guard `find(id)&.active? && sequence == ...` becomes a `with` chain. The pinned `^sequence` turns "same SEQUENCE" into a pattern match:

  ```elixir
  with %{} = booking <- Booking.find(id),
       true <- Booking.active?(booking),
       %Mail.Booking{sequence: ^sequence} = mail <- Booking.mail(id) do
  ```

## Rails → Go

- One job class becomes two types: an args struct, which is the JSON in `river_job.args`, and a worker that embeds `river.WorkerDefaults`. The kind string replaces the class name. `go/internal/booking/job.go`:

  ```go
  type NoticeArgs struct {
      ID     int64     `json:"id"`
      Notice mail.Kind `json:"kind"`
      Sealed string    `json:"sealed"`
  }

  // Kind is the job kind, the same name as its queue.
  func (NoticeArgs) Kind() string { return NoticeQueue }
  ```

- `wait: ->(executions) { 2**executions }` becomes a `NextRetry` method on the worker:

  ```go
  func (*noticeWorker) NextRetry(job *river.Job[NoticeArgs]) time.Time {
      return time.Now().Add(time.Second << job.Attempt)
  }
  ```

- Instead of a `retry_on` block, `Work` decides for itself whether to mail anyway. Returning an error asks River to retry:

  ```go
  rec, err = b.sync(ctx, kind, rec, title)
  if err != nil && (!errors.Is(err, calendar.ErrGoogle) || job.Attempt < job.MaxAttempts) {
      return err
  }

  return b.notify(ctx, kind, rec, title, job.Args.Sealed)
  ```

- `discard_on` and friends become a marker error that River recognises:

  ```go
  return record{}, "", false, river.JobCancel(err) //nolint:wrapcheck // River reads its own marker.
  ```

- The transactional enqueue is explicit. The booking code receives the `pgx.Tx` and hands it to River:

  ```go
  _, err := s.jobs.InsertTx(ctx, tx, NoticeArgs{ID: id, Notice: kind, Sealed: s.sealer.seal(token)}, nil)
  ```

- `config/queue.yml` becomes a Go map. Every worker must be registered before the client exists, so `Wire` builds the nodes, adds their workers, creates River, and only then subscribes the reminder (`remind.Follow(n.Book, n.Jobs)`):

  ```go
  var queues = map[string]river.QueueConfig{
      auth.MagicLinkQueue: {MaxWorkers: magicLinkJobs},
      booking.NoticeQueue: {MaxWorkers: noticeJobs},
      booking.MailQueue:   {MaxWorkers: mailJobs},
      reminder.Queue:      {MaxWorkers: reminderJobs},
  }
  ```

- `set(wait_until:)` becomes `ScheduledAt` on a plain `Insert`. The listener runs after the booking's commit, so there is no transaction for it to join:

  ```go
  _, err = jobs.Insert(ctx, Args{ID: id, Sequence: booked.Sequence}, &river.InsertOpts{ScheduledAt: sendAt})
  ```

## Rails → go-fiber

- go-fiber runs the same River client and workers as go, because `internal/app` wires everything below HTTP once. What Fiber changes is how many processes there are: Fiber's prefork mode would fork one child per core. `go/internal/web/README.md` explains why it stays off:

  ```text
  Prefork is off: one process, `GOMAXPROCS` = cores, one pgx pool of
  `GOMAXPROCS` connections and one River client, as the chi build. Prefork
  would start one child per core, each with its own pool and River client,
  which breaks the root C8 pool rule and runs every job queue N times; and
  on macOS `SO_REUSEPORT` does not spread connections across the children.
  ```

- Shutdown drains HTTP first, then the job workers, under one deadline, the same for both stacks (`serveUntilDone`):

  ```go
  return errors.Join(serveErr, srv.Shutdown(shutdownCtx), jobs.Stop(shutdownCtx))
  ```

## What differs and why

- **Enqueue inside the transaction or after the commit.** All three insert the notice job in the same transaction as the row (`perform_later` on Solid Queue's shared connection, `Repo.transact`, `InsertTx`), so a committed booking always has its job and a rolled-back one never has. Rails enqueued after the commit until 2026-11-29 (rails booking B6); Active Job's `enqueue_after_transaction_commit` stays off for `Booking::NoticeJob`, or the job would wait for the commit again. Until 2026-11-29 all three builds queued the reminder from an event listener after the commit, so that window existed everywhere for reminders; root V8 now asks for it in the write's transaction. Rails announces the event inside the transaction (`Booking::Booking#queue_notice`), so `Reminder.schedule` queues the job there, its SEQUENCE and start taken from the event's payload (rails reminder B1, B2). Phoenix and Go queue it inside the same transaction too (root V8): Phoenix's follower runs in `Events.announce/2` before the commit, and Go's `Listener` gets the change's transaction and queues with `InsertTx`.
- **A failed mail after a successful insert.** Go guards a retried confirmation: when `GoogleEventID` is already stored, `(*Booking).confirm` inserts nothing again (`TestAConfirmationRetriedAfterItsMailsFailedInsertsNothingAgain`); since wave 28 Go queues each copy as its own `booking_mail` job, so a failed owner copy never resends the booker's. In Phoenix, an SMTP failure raises `Swoosh.DeliveryError` (`phoenix/lib/mail/README.md`) and Oban retries the whole job, and until 2026-11-29 `CalendarSync.sync/2` had no such guard for `"confirmation"`, so that retry inserted a second calendar event. Writing this corpus found it; Phoenix booking B4 and V5 now record it, with a clause that skips the insert when `google_event_id` is set and a test in `phoenix/test/booking/notice_job_test.exs`. Rails retried only `Calendar::Error` until 2026-11-29, so a mail error failed the job with no duplicate and no mail; now `retry_on` covers `Mailing::FAILURES` too, and the job's serialized `notice_state` lists the steps it finished (`calendar`, `booker`, `owner`), so the retry neither inserts again nor mails a copy twice (rails booking B7, mail B1).
- **Uniqueness is replaced by SEQUENCE.** Until wave 28 no build used Oban `unique` or River `UniqueOpts`. Rails uses a Solid Queue concurrency limit only to run one booking's notice jobs one at a time (`limits_concurrency to: 1`, key `booking-notice-<id>`, root V6), not to drop duplicates. Root V8 now asks for one reminder per booking and SEQUENCE; Phoenix's `ReminderJob` is Oban `unique` on both, and Go's reminder sets River `UniqueOpts{ByArgs: true}`. Reminders are never dequeued. Each one carries the SEQUENCE it was queued with, and a job whose booking moved on, even away and back to the same start, sends nothing (`rails/packs/reminder/README.md`). This works the same on every queue library, which is why it was chosen.
- **Default retries are not the same default.** Rails' README rule "no retry policy beyond the stack's default" means no retry under Active Job, up to 20 attempts under Oban, and River's own default under Go until wave 28, when Go gave the reminder and magic-link jobs 5 attempts. A failed reminder mail is retried in Phoenix and Go but not in Rails.
- **Concurrency is sized differently.** Rails runs 3 threads shared by all queues, Phoenix 3 per queue, and Go 2, 5 and 2 workers. All of them share the build's one DB pool with the web requests (`bench/results/2026-11-29/config-*.md`).
- **Listener errors land in different places.** A raising Rails subscriber rolls the write back with its job, since it runs inside the transaction; it used to fail the booker's request after the commit. A Phoenix follower's error raises inside the write's transaction and rolls the booking back (500) since wave 28; before, a `:telemetry` handler logged it, because `:telemetry` would otherwise detach it for every later booking. Since wave 28 a Go `Listener` runs inside the change's transaction too, so its error rolls the change back and answers 500.
- **Sealed tokens cross processes.** The notice job carries the booker's raw token encrypted, so the mail can link `/b/:token` (root V9). Go derives the key from `CALENDEX_SECRET_KEY`. Without it, the key is random per process, and a job run by another process mails without the link (`go/internal/booking/README.md`). Job arguments outlive the process that wrote them.
- **Bug that taught this:** `bench` B1. The contract read the owner's newest mail expecting the magic link, but the notice job's mail landed first, and Rails failed. Job output order is not request order.

## Exercises

1. **Port Go's double-insert guard to Phoenix.** In `phoenix/lib/booking/calendar_sync.ex`, add a `sync/2` clause for `"confirmation"` when `google_event_id` is already set that returns `:ok` without calling `Calendar.insert_event/1`. Proof: a test in `phoenix/test/booking/notice_job_test.exs` that makes the first `perform/1` fail at mail and the second succeed, then asserts the Bypass fake saw one insert (mirror `TestAConfirmationRetriedAfterItsMailsFailedInsertsNothingAgain` in `go/internal/booking/job_test.go`).
2. **Add queue-level uniqueness to the reminder.** Go has it since wave 28: `Args.InsertOpts` in `go/internal/reminder/job.go` sets `UniqueOpts{ByArgs: true}`, proven by `TestScheduleQueuesOneRiverJobPerBookingAndSequenceInTheTransaction`. Do the same in Phoenix with the `unique:` option of `use Oban.Worker` in `phoenix/lib/reminder/reminder_job.ex`, proven in `phoenix/test/reminder/reminder_test.exs`.
3. **Give the Phoenix reminder the notice job's retry policy.** Add `max_attempts: 5` and a `backoff/1` callback to `Calendex.Reminder.ReminderJob`. Proof: extend the test "runs on its own queue (phoenix C4), at the time given" in `phoenix/test/reminder/reminder_job_test.exs` to assert `job.max_attempts == 5`. Then write down how this would now differ from Rails and Go.
