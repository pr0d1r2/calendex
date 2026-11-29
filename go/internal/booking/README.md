# booking node (Go): choices Rails did not fix

The node spec (`SPEC.md`) is the law and `rails/packs/booking/README.md`
the binding readings (root C16); ids, field names, status codes, formats
and the table follow them. These are the choices the Go stack made where
neither said, and the places it reads Rails differently.

- API: `booking.New(booking.ConfigFromEnv(os.Getenv), pool,
  booking.Deps{Hours, Calendar, Mailer})`; `Routes(jobs)` mounts `/`,
  `/admin`, `/b/{token}` (+ `/cancel`, `/reschedule`), `/{slug}` and
  `/{slug}/bookings`; `AddWorkers(workers)` registers the notice worker
  (queue and kind `booking_notice`, `NoticeQueue`) and the mail worker
  (`booking_mail`, `MailQueue`); `UseJobs(jobs)` is where the notice
  queues its mail, set once River exists. `Calendar`, `Mailer`
  and `Jobs` are interfaces that `*calendar.Calendar`, `*mail.Mailer` and
  `*river.Client[pgx.Tx]` satisfy; `DB` is `queries.DBTX` plus `Begin`.
- For other nodes (reminder): `Find(ctx, id)` → `(Summary, found, error)`,
  `Remind(ctx, id, origin)` queues the reminder's two copies, `Upcoming(ctx, since, until)` → active `[]Summary` starting in
  `[since, until)` by start (Rails takes a Ruby range, either end), and
  `Follow(Listener)`: `func(ctx, tx, Event{Name, ID, StartAt, Sequence})
  error`, names `Booked`, `Rescheduled`, `Cancelled` = the Rails event
  strings, called inside the change's transaction, before its commit, so
  what a listener queues on `tx` (the reminder) commits with the change
  or not at all (root V8). A listener error rolls the change back and
  answers 500; until wave 28 listeners ran after the commit, where a
  failed reminder insert answered 500 for a stored booking and the
  reminder was lost (review).
- Transactional enqueue: the booking (or cancel, or move) and its notice
  job are inserted in one transaction (`InsertTx`), so a refused insert
  queues nothing and a committed one always has its job. Rails commits
  first and enqueues after; the job still runs only after the commit
  (root V6).
- Race (root V2, booking V1): two overlapping inserts can each wait on
  the other's uncommitted row in the exclusion check, and PostgreSQL
  aborts one as a deadlock (40P01) after `deadlock_timeout`, not 23P01:
  a real 50-way race first gave 1 × 303 and 49 × 500 (booking B1). A
  booking change that deadlocks runs again, 3 runs in all, and one still
  deadlocked answers 409, never 500, as Phoenix does and root V2 says.
  A global advisory lock that queued every booking write (wave 12) went
  (booking:T5, B2): no other build had it (root C4). Without any lock,
  deadlock chains cost `deadlock_timeout` (1 s) each and exhausted the
  pool (0 wins and 60 s timeouts in 2 of 7 HTTP races, root B8). Now
  every build takes the same per-day lock (B3): the insert's and the
  move's transaction first run, for every UTC calendar date d that the
  padded range `[start_at - buffer_before, end_at + buffer_after)`
  touches, ascending (a move: the old and the new range's dates
  together, each once; the old one read with the booking, before the
  transaction), sqlc's `LockBookingDay`:

  ```sql
  SELECT pg_advisory_xact_lock(hashtext('calendex:booking:' || $1::text))
  -- $1 = d as 'YYYY-MM-DD'
  ```

  Overlapping writes queue on a shared date and the later one meets the
  committed row as 23P01 (409). The exclusion constraint still guards;
  the 40P01 retry stays. Cancel takes no lock.
- Notice job: River `MaxAttempts` 5 and `NextRetry` 2^attempt s (2, 4,
  8, 16). Any calendar error retries; on the last attempt the mail goes
  anyway, whatever the error (root V6; until wave 28 only `ErrGoogle`
  did, so an unreadable credential never confirmed). An unknown kind or a
  missing booking cancels the job (`river.JobCancel`).
- Steps and retries (root V6, booking:V9): the notice does its calendar
  call, then queues its mail as two `booking_mail` jobs (`MailArgs`, one
  per copy, `UniqueOpts.ByArgs` over booking, kind, recipient and the
  notice's job id), so a retried notice queues no copy twice and a failed
  copy is retried alone. A confirmation's inserted event is stored at
  once (`SetEvent`); one whose store fails is deleted again, so the
  retry's insert is the only event; one already stored is not inserted
  again. `SetEvent` answers whether the booking was cancelled meanwhile:
  the event is then deleted and its id cleared (`ClearEvent`), nothing
  mailed; a failed delete keeps the id for the retry or the cancel
  notice. Cancel deletes, then clears the id and queues its mail in one
  transaction; a retry deletes again and the calendar's 404 or 410 is
  done (calendar:V6). The Meet link stays for the cancel mail. A
  reschedule retried after its mail failed to queue sends the same PATCH
  again, which changes nothing.
- One at a time (root V6, booking:V8): each notice or mail job has a
  turn, its own id for a notice, the queuing notice's (`origin`) for a
  mail. A job runs only when no `booking_notice` or `booking_mail` job of
  its booking with an earlier turn is unfinished (`TurnTaken` reads
  `river_job`, GIN index on `args`); else `river.JobSnooze(1 s)`, which
  River does not count as an attempt. Chosen over an advisory or row
  lock: a lock held across the calendar call holds a pool connection for
  up to its 2 s timeout (plus a refresh) per waiting job, and a lock
  gives mutual exclusion but not order, so a cancel could still run
  before its booking's confirmation. Job ids are in commit order per
  booking: a cancel or move updates the booking row, so it waits for an
  earlier change's commit before its own job gets an id.
- Sealed token: AES-256-GCM (`cipher.NewGCMWithRandomNonce`), key
  HKDF-SHA256 of `CALENDEX_SECRET_KEY` with the info `calendex booking
  token`, additional data `booking/token` (Rails' purpose), unpadded
  base64url. Without the secret the key is random per process; a job
  queued by another process then mails without the link.
- `week` is read strictly as `YYYY-MM-DD` (`time.Parse`); Rails'
  `Date.iso8601` also takes `2026-W49-1` and `20261207`. `start_at` is
  RFC 3339 (fractions and any offset), Rails' `Time.iso8601`.
- `tz`: `time.LoadLocation`, refusing `""` and `"Local"`. On a
  case-insensitive file system (macOS) the system zoneinfo may also load
  `europe/warsaw`, which TZInfo refuses; no page or test depends on it.
- Validation messages are the Rails en messages in Rails' order, one per
  failed rule (`Name can't be blank`, `Email is invalid`, `Start time is
  invalid`, `Zone is invalid`, `<label> needs an answer`, the 255
  character limits). A field sent twice takes its last value, as Rack.
- `/admin` "today" is the UTC day, as Rails' `Time.current` with
  `config.time_zone = 'UTC'`; the times are shown in the owner's zone.
- Reschedule of a booking cancelled between the page's checks and the
  move moves nothing and answers 303 `/b/:token` (the move's `UPDATE`
  matches active rows only); Rails would move it.
- SEQUENCE (root V7): `MoveBooking` sets `sequence = sequence + 1` and
  returns it. The `UPDATE` locks the row, so a move racing another waits
  for its commit and counts on from its SEQUENCE; the listeners get the
  new one. `TestTwoRacingMovesNeverShareASequence` holds one move's
  transaction open while a second waits, and reads 1 then 2.
- `/:slug` is chi's `{slug:[a-z0-9-]+}`: static routes (`/up`, `/login`,
  `/admin`) win over it in chi's tree, and two-segment paths never reach
  it. No `_method` override: every booking form is a plain POST.
- Seed: Go has no `db:seed`; the contract run loaded the seed (intro-30
  and Mon-Fri 09:00-17:00, idempotent) with `psql` into the dev database
  only, never a test one.
- Page text is the Rails locale's, as constants; templ renders it.
