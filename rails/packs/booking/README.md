# booking pack: choices the other builds copy

The node spec (`SPEC.md`) is the law; these are the readings the Rails build
chose where it was silent. Phoenix and Go copy them so the three builds
serve the same booker pages and hold the same rows.

## Table

- `bookings`: the spec columns plus `id`, `created_at`, `updated_at`
  (root V12). `start_at`, `end_at`, `cancelled_at` are `timestamp` (no
  zone) holding UTC; `buffer_before`, `buffer_after` are `interval`, copied
  from the event type at booking time (default `0`); `answers` `jsonb`
  default `{}`; `sequence` integer default `0`; `tz` the booker's zone
  name; `google_event_id`, `meet_url`, `cancelled_at` nullable, every other
  column `NOT NULL`. Unique index on `token_sha256`, index on
  `event_type_id`, check `start_at < end_at`.
- Exclusion constraint `bookings_no_overlap`:
  `EXCLUDE USING gist (tsrange(start_at - buffer_before, end_at + buffer_after) WITH &&) WHERE (cancelled_at IS NULL)`.
  Root V2 writes `tstzrange`, which PostgreSQL refuses in an index
  (`timestamptz - interval` is not immutable): booking B1. Over UTC
  `timestamp` columns `tsrange` means the same thing. No extension needed.
- No foreign key to `event_types`: availability deletes event types freely,
  and a booking keeps its own times and buffers. A booking whose event type
  is gone shows the title `Meeting`; its reschedule page is 404.

## Pages

- `GET /` lists active event types: `#event-types`, rows
  `#event-type-<slug>`, each a link to `/<slug>`; none: `#no-event-types`.
- Slot page `GET /:slug?week&tz` and `GET /b/:token/reschedule`: `#time-zone`,
  `#google-notice` when the fake Google failed (slots then leave its busy
  out, root V5), `#previous-week` and `#next-week` links (same `tz`), one
  `<section id="day-YYYY-MM-DD">` per date, each slot a
  `<button type="submit" name="start_at" value="<ISO 8601 UTC>" id="slot-<unix>">`
  showing the local `HH:MM`. A `week` that is not `YYYY-MM-DD` means today
  in `tz`; an unknown `tz` means the owner's zone (`CALENDEX_TIME_ZONE`).
  The reschedule page defaults to the booking's own `tz`.
- The slot page is one form `#booking-form` posting to `/:slug/bookings`:
  hidden `tz`, `name`, `email`, one `answers[<key>]` per question, and the
  slot buttons as its submits. The reschedule page is one form
  `#reschedule-form` posting `start_at` to `/b/:token/reschedule`.
- The booker's token never reaches the log: `/b/` is in
  `config.filter_redirect` (the 303 to `/b/:token` logs `Redirected to
  [FILTERED]`), and `CalendexFilteredPath` (app shell) logs a request for
  `/b/...` as `Started GET "[FILTERED]"` (root V9).
- `/b/:token`: `#booking-status` (`data-status="active|cancelled"`),
  `#booking-when` in the booker's zone, `#meet-link` when there is one, and
  while active `#reschedule-link` and the form `#cancel-form`.
- Refusals render one page with `#problem`: unknown slug or token `404`,
  token after the booking's start `410` (cancel and reschedule too), slot
  not free `409`, fake Google failing on a POST `503` (nothing stored),
  reschedule `start_at` not ISO 8601 `422`. A booking POST that fails
  validation answers `422` with the slot page again and `#errors`.
- Validation: `name` and `email` are trimmed first (a pasted address
  with spaces or a newline passes, stored trimmed), then `name` present,
  `email` matches the stack's standard address
  pattern (Rails `URI::MailTo::EMAIL_REGEXP`), `start_at` ISO 8601 (any
  offset, read as UTC), `tz` an IANA zone, each required question answered.
  Answers are kept only for the event type's question keys, trimmed, blank
  ones dropped.
- A slot is free when it is in the computed slots right now (booking V2):
  the booking's local date in `tz` is computed with Google asked. The
  exclusion constraint settles a race between two such checks (409).
  Two racing writes of overlapping ranges can each wait on the other's
  uncommitted row in that check, and PostgreSQL aborts one with `40P01`
  (`ActiveRecord::Deadlocked`): `Booking::Booking.retrying` runs the insert
  or move again (3 tries), and a deadlock on the last try is 409 too, not
  500 (B2; Phoenix `Commit.run/2`).
- Day locks (root V2, root B8, B3): those waits form cycles that
  PostgreSQL breaks only after `deadlock_timeout` (1 s), so under a race
  the retries pile up. The insert and the move therefore run in one
  transaction whose first statements are, for every UTC calendar date d
  that the padded range `[start_at - buffer_before, end_at +
  buffer_after)` touches, ascending (a move: the old and the new range's
  dates together, each once):

  ```sql
  SELECT pg_advisory_xact_lock(hashtext('calendex:booking:' || $1::text))
  -- $1 = d as 'YYYY-MM-DD'
  ```

  Two overlapping ranges share a date, so they queue on its lock and the
  later one meets the committed row as an exclusion violation (409). The
  lock ends with the transaction. The 40P01 retry stays. Cancel takes no
  lock. Rails: `Booking::Booking::LOCK_SQL`, `.locked`, `.days`; the same
  SQL in Phoenix (`Calendex.Booking.Bookings.lock_days/1`) and Go
  (`LockBookingDay`).
- Cancel is idempotent: a second cancel answers 303 and sends nothing. A
  cancelled booking cannot be rescheduled: GET and POST reschedule answer
  `303 /b/:token`, also when the cancel commits while the reschedule
  request runs (root V9, B5): the move re-reads the row under its locks
  with `cancelled_at IS NULL` (Rails `Booking::Booking.movable`, Go
  `MoveBooking`) and, finding none, moves and queues nothing. A
  reschedule keeps the booking's length and buffers and adds 1 to
  `sequence`.
- `/admin`: `#admin-nav`, `#logout-form`, table `#bookings` with rows
  `#booking-<id>` (time in the owner's zone, event type, name and email,
  `Booked` or `Cancelled`) for bookings ending today or later, by start, at
  most 500; none: `#no-bookings`. Today is the owner's date in
  `CALENDEX_TIME_ZONE` (root V4); it was the UTC date until 2026-11-29.

## Job

- One job class, queue `booking_notice`, arguments `(booking id, kind,
  sealed token)`, kind `confirmation` | `reschedule` | `cancel`. It is
  queued inside the transaction that books, moves or cancels (root V6,
  B6), so a committed change always has its job and a rolled-back one
  none. Solid Queue has no `connects_to` here: its rows go through the
  app's own connection, and `enqueue_after_transaction_commit` is off. It
  runs
  the calendar call, then `Mailing.deliver(kind, ...)` to the booker, then
  to the owner. Each step reads the booking as it stands when the job runs
  (root V6):
  - confirmation inserts the event of an active booking that has no event
    id yet, then stores its id and Meet link under the row lock while the
    booking is still active (`Booking#hold_event`); a booking cancelled
    while the insert was in flight stores nothing, and the job deletes the
    event it just made. A confirmation for a cancelled booking sends
    nothing.
  - reschedule moves the stored event to the booking's current time; for
    a cancelled booking it does nothing and mails nothing, leaving the
    event to the cancel job.
  - cancel deletes the stored event and then clears `google_event_id`: the
    id is kept only while the booking is active. Google answering `404` or
    `410` means the event is gone already, which counts as deleted.
- One booking's notice jobs run one at a time: `limits_concurrency to: 1,
  key: "booking-notice-<id>"` (Solid Queue semaphores, in the same
  database; a spec queues two jobs on Solid Queue and sees the second
  blocked). Jobs of different bookings run side by side.
- `Calendar::Error`, a malformed Google reply included, retries: 5
  attempts in all, waiting `2^n` seconds after attempt `n` (2, 4, 8, 16).
  After the fifth failure the mail is sent anyway without a Meet link; the
  owner's copy says so (root V6). An SMTP failure (`Mailing::FAILURES`)
  retries on the same schedule.
- A retry repeats no step already done (root V6): the job's serialized
  data (`notice_state`) carries the steps it finished (`calendar`,
  `booker`, `owner`) and the id of an event still to delete, so an SMTP
  failure on the owner's copy after the insert neither inserts again nor
  mails the booker twice. The stored event id guards a confirmation run
  twice too. The fake Google cannot take a client-chosen event id (it
  derives the id from the request body and owns the `id` field), so the
  guard is the stored id, not an idempotent insert answered `409`.
- The raw token reaches the booker's mail without being stored: the
  request encrypts it (Rails `MessageEncryptor`, key derived from
  `CALENDEX_SECRET_KEY`) into the job argument, and the job decrypts it to
  build `http://localhost:$PORT/b/:token`. Only the booker's copy carries
  that link (mail README).

## Public API (Rails)

- `Booking.find(id)` → `Booking::Summary(id, event_type_id, start_at,
  end_at, name, email, tz, created_at, cancelled_at)` or nil;
  `Summary#active?`.
- `Booking.mail(id)` → `Mailing::Booking` without the token link, or nil.
- `Booking.upcoming(range)` → active `Booking::Summary` starting in the
  time range, by start.
- `Booking::EVENTS`: `booked.booking`, `rescheduled.booking`,
  `cancelled.booking`, each instrumented inside the write's transaction,
  right after its NoticeJob is queued, with payload `{ id:, sequence:,
  start_at: }` as written (Rails `ActiveSupport::Notifications`; Phoenix
  `Phoenix.PubSub` or `:telemetry`, Go a callback list), so reminder can
  follow bookings without booking depending on it and queue its job in
  the same transaction (root V8). A listener that raises rolls the write
  back; until 2026-11-29 the controllers announced after the commit, so
  a raising listener answered 500 for a committed booking whose reminder
  was lost (B8).

## Seed

`rails/db/seeds.rb` loads the contract suite's seed (`intro-30`, Monday
to Friday 09:00-17:00), idempotent, and never in test (`contract_seed` in
`config/booking.yml`): `parallel:setup` seeds every worker database, and
seeded rows break the specs that build their own.

## Routes

`/:slug` matches one segment of `[a-z0-9-]+`; `/admin`, `/b/...`,
`/login`, `/logout` and `/up` are drawn before it. A pack drawn after
booking (by name) must not add a one-segment path.
