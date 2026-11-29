# booking node: Phoenix choices

The node spec (`SPEC.md`) is the law and `rails/packs/booking/README.md`
holds the readings every build copies (root C16). This file records only
what the Phoenix build had to choose where Rails did not already fix it.

- Public API (the facade `Calendex.Booking`): `find/1` → a summary or
  nil, `mail/1` → `%Calendex.Mail.Booking{}` without the token link, or
  nil, `upcoming(from, to)` → active summaries starting in `[from, to)`
  (Rails takes one Range), `active?/1`, and `follow/2`. A summary is the
  struct `Calendex.Booking.Summary` (Rails' `Booking::Summary` members);
  the Boundary exports only `{Web, :all}`, since Credo's
  ModuleDependencies counts every module the facade's manifest names and
  an eleventh would not fit, so callers read its fields and the facade's
  `summary()` type rather than name the module.
- Events: `Calendex.Booking.follow(name, fun)` registers a follower
  (`:persistent_term`, set at boot); each change, `:booked`,
  `:rescheduled` or `:cancelled`, calls `fun.(kind, id)` inside the
  write's transaction, before the commit (`Events.announce/2`, root V8,
  V10), so reminder's job commits with the booking or move. A follower's
  `{:error, reason}` raises there and rolls the write back. Until wave 28
  these were `:telemetry` events after the commit; `:telemetry` detaches
  a handler that raises, so reminder logged its errors and the reminder
  was lost (B9). No PubSub: a subscriber process would see a change
  later than the commit.
- Table: `start_at`, `end_at`, `cancelled_at`, `created_at`, `updated_at`
  are `timestamp(6)` columns (Ecto `:utc_datetime_usec, precision: 6`);
  the schema reads `start_at`, `end_at` as `:utc_datetime` (whole
  seconds, as the slots are), the rest with microseconds. Buffers are
  `interval` columns; the Ecto type `Calendex.Booking.Minutes` maps them
  to whole minutes. The exclusion constraint is the Rails SQL in an
  `execute` (Ecto has no `EXCLUDE` DDL); `exclusion_constraint/3` on the
  changeset turns PostgreSQL's `23P01` into `{:error, :taken}`, so a race
  is a 409, never a raise. Strings are `varchar` without a limit.
- Commit and job: a booking, a move and a cancel commit their row and the
  `NoticeJob` in one `Repo.transact`, so no committed change lacks its
  job (Rails enqueues after the commit, outside it). Two inserts of
  overlapping ranges can each wait on the other's uncommitted row in the
  exclusion check, and PostgreSQL aborts one with `40P01`: `Commit.run/2`
  runs that transaction again (3 tries, then taken), so a race answers
  409, not 500 (B2; Rails maps `Deadlocked` too since its booking B2).
  Those waits form cycles PostgreSQL breaks only after `deadlock_timeout`
  (1 s), so the insert's and the move's transaction first run, for every UTC
  calendar date d that the padded range `[start_at - buffer_before,
  end_at + buffer_after)` touches, ascending (a move: the old and the
  new range's dates together, each once), the same SQL as Rails and Go
  (root V2, root B8, B3; `Bookings.lock_days/1`):

  ```sql
  SELECT pg_advisory_xact_lock(hashtext('calendex:booking:' || $1::text))
  -- $1 = d as 'YYYY-MM-DD'
  ```

  Overlapping writes then queue on a shared date; the retry stays. The
  in-process race no longer exhausts the test pool. Cancel is one
  `UPDATE ... WHERE cancelled_at IS NULL` (Rails: a row lock), so only
  one of two concurrent cancels queues mail. A move first locks its row
  only while active (`Bookings.lock_active/1`, `SELECT .. WHERE
  cancelled_at IS NULL FOR UPDATE`; Ecto's update `filters` cannot say
  `IS NULL`), so a booking cancelled
  after the page's checks moves nothing and answers 303 `/b/:token`, as
  Go's guarded `MoveBooking` (B5, V6; Rails would move it). The lock
  answers the row as locked, and the move takes SEQUENCE + 1 from it, not
  from the struct the request read: two moves of one stale read (a double
  submit) wrote the same SEQUENCE (B7, V9, root V7).
- Digest: `token_sha256` is checked 64 lowercase hex and its unique
  index declared (`unique_constraint`), as Rails validates (B6). `taken/1`
  answers only the exclusion error with `:taken`; a duplicate digest is a
  bug and raises.
- Job: `Calendex.Booking.NoticeJob`, Oban queue `booking_notice` (limit
  3, as Rails' 3 job threads), args `%{"id", "kind", "sealed"}` (Rails'
  positional `(id, kind, sealed)`), `max_attempts: 5`, `backoff/1` 2, 4,
  8, 16 s. On the fifth attempt a calendar error no longer returns
  `{:error, _}`: the mail goes without a Meet link; a reply without an
  event id is such an error (calendar V6). An unknown kind raises. The
  calendar half lives in `Calendex.Booking.CalendarSync`.
- One notice job of a booking at a time (root V6, V8): Oban OSS has no
  per-key concurrency, so a job first asks `Calendex.Booking.Turn.ahead?/1`
  whether an older notice job of its booking is unfinished (available,
  scheduled, executing, retryable, suspended) and snoozes 1 s while one
  is; only the oldest runs, so jobs run in the order queued. A cancel's
  job ran beside the confirmation's insert still in flight: the event
  was kept on a cancelled booking and REQUEST mailed after CANCEL (B8).
  Chosen over `pg_advisory_xact_lock` in a job transaction, which would
  hold a pool connection across the 2 s calendar call (6 s with a 401
  refresh); the snooze holds nothing. Oban's Lifeline (5 min) frees a job
  a crash left executing, which would otherwise hold its booking's later
  jobs back; Pruner drops finished jobs after a day (config.exs).
- Steps across retries: the inserted event's id and Meet link go onto
  the job's stored `meta` first (`Turn.done/3`, one `meta || ...`
  update, which Oban's own acks leave alone), then onto the booking only
  while it is active (`Bookings.keep_event/3`, one `UPDATE .. WHERE
  cancelled_at IS NULL`); cancelled meanwhile, the event is deleted and
  nothing mailed. Once the calendar step is done, `meta.synced` says so
  and a retry (a failed mail) only mails. A reschedule of a booking
  cancelled by the time it runs updates and mails nothing; the cancel's
  job follows. A delete answered 404 or 410 is done (calendar V6).
- Sealed token: `Plug.Crypto.encrypt/3` (the endpoint's
  `secret_key_base`, from `CALENDEX_SECRET_KEY` in production, salt
  `booking/token`), opened with `max_age: :infinity`; Rails'
  `MessageEncryptor` likewise has no expiry. The `/b/:token` link base is
  `CalendexWeb.Endpoint.url/0`, as auth's magic link.
- Slot page: `GET /:slug` is `EventTypeController.show`, which answers
  an unknown slug with the 404 problem page and otherwise
  `live_render`s `Calendex.Booking.Web.SlotLive` with a session of
  `slug`, `week`, `tz` and `slots`: the week computed once, packed as
  plain terms (`Week.packed/3`: Unix starts, first date, zone, time).
  The HTTP mount and the socket mount of that page view both show it, so
  one view asks Google once (B10, V11); a mount whose packed week is over
  10 s old, or in another zone (a later reconnect), computes it again,
  so nothing is cached past its page view (root C4). The 422 render
  carries no `slots` and computes the week in each mount. The LiveView is not mounted at the router, so a
  LiveView can still answer 404 with `#problem` (a LiveView mount has no
  status of its own) and the week links are plain hrefs. A slot button
  submits `#booking-form` to the LiveView (`phx-submit`), which keeps the
  typed fields, renders the chosen start as a hidden `start_at` and sets
  `phx-trigger-action`, so the browser POSTs the form over HTTP (phoenix
  C3). The dead render carries no hidden `start_at`, so the contract
  suite's replayed hidden fields are `_csrf_token` and `tz`. A slug that
  went away between the HTTP render and the socket mount redirects to
  itself (then 404).
- 422: `BookingController` renders the same LiveView with status 422 and
  the fields sent and their reasons in its session (`form`, `errors`),
  so the refused page is the slot page again with `#errors`. Reasons copy
  Rails' messages (`Name can't be blank`, `Email is invalid`, `Start time
  is invalid`, `Zone is invalid`, `<label> needs an answer`, `... is too
  long (maximum is 255 characters)`), in Rails' order.
- Reschedule page: a plain controller page (`RescheduleHTML`) sharing the
  days component `Calendex.Booking.Web.Days` with the LiveView.
- `start_at`: `DateTime.from_iso8601/1`, so an offset is required; a time
  without one is 422 (Rails' `Time.iso8601` reads it as server-local
  time). A start on a whole second is truncated to second precision, so
  it compares equal to a slot; a fractional one is never a slot (409).
- `week`: only `YYYY-MM-DD` (regex, then `Date.from_iso8601/1`); Ruby's
  `Date.iso8601` also takes `2026-W50-1` and `20261207`, which here fall
  back to today, as the reading says.
- `tz`: any name `DateTime.now/2` with `Tz.TimeZoneDatabase` accepts, kept
  as given (Rails keeps TZInfo's identifier, the same string for every
  zone the suite uses).
- `/admin`: "today" is UTC midnight, as Rails' `Time.current` with
  `config.time_zone = 'UTC'`; times shown in `CALENDEX_TIME_ZONE`. The
  header is availability's `Components.header/1` (`#admin-nav`,
  `#logout-form`, `h1`).
- Text: literal strings copied from Rails' `en.yml`, no Gettext;
  `Calendex.Booking.Web.Clock` writes the `booking_day`, `booking_clock`
  and `booking_moment` formats with `Calendar.strftime/2`.
- Seed: `priv/repo/seeds.exs` (`mix run priv/repo/seeds.exs`), idempotent,
  never run by any test alias, so the test databases stay empty (Rails'
  `contract_seed` flag guards `parallel:setup`; Mix has no such step).
- Tests: the exclusion constraint makes an insert wait for any open
  transaction holding an overlapping row, so two async sandboxed tests
  booking the same time block or deadlock each other. The factory
  (`test/support/booking_factory.ex`) hands each test process its own
  working day 2 to 6 weeks ahead, in turn from one `:atomics` counter
  (started in test_helper.exs): `System.unique_integer/1` counts every
  unique integer the VM hands out, so two tests side by side could draw
  the same day modulo 25 (B11). The 50-way race
  (`Calendex.Booking.BookerRaceTest`, not async) runs outside the sandbox
  with real commits and truncates what it wrote.
