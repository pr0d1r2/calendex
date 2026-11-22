# reminder node: Phoenix choices

The node spec (`SPEC.md`) is the law and `rails/packs/reminder/README.md`
holds the readings every build copies (root C16). This file records only
what the Phoenix build had to choose where Rails did not already fix it.

- Public API (the facade `Calendex.Reminder`): `schedule(id, now)` →
  `{:ok, job}` or `:none` (no booking, cancelled, `start - 24 h` before
  `now`); `follow/0`; `followed/0` (Rails `FOLLOWED`, the booked and
  rescheduled names of `Calendex.Booking.events/0`); `lead/0` = 86 400 s
  (Rails `LEAD`). `schedule/2` takes `now`, so tests need no clock stub;
  the event handler passes `DateTime.utc_now/0`.
- Following: `follow/0` attaches one `:telemetry` handler,
  `"calendex-reminder"`, to both events; `Calendex.Application.start/2`
  calls it before starting the supervisor (Rails: the pack initializer's
  `after_initialize`). A second call changes nothing, where Rails would
  subscribe twice. The handler runs in the process that announced the
  change, after booking's commit, as Rails' subscriber does.
- A handler error is logged (`reminder not scheduled for ...`) and not
  raised: `:telemetry` detaches a handler that raises, and every later
  booking would then go without a reminder. Rails' subscriber error
  would reach the booker's request instead. Booking's own
  `EventsTest` announces id 42 from a test without a database
  connection, so the suite logs this line once.
- Job: `Calendex.Reminder.ReminderJob`, Oban queue `reminder` (limit 3,
  as the other queues), args `%{"id", "sequence"}` (Rails' positional
  `(id, sequence)`), `scheduled_at: start - 24 h` (UTC), Oban's default
  `max_attempts` (20) and backoff, as Rails keeps Solid Queue's default.
  A refused mail raises `Swoosh.DeliveryError` (mail README), so Oban
  retries it. No uniqueness: a booking has one job per booked or
  rescheduled event, and only the one whose SEQUENCE matches sends.
- The SEQUENCE a job carries is read through `Calendex.Booking.mail/1`
  (booking's summary has none), as Rails reads `Booking.mail(id).sequence`.
- Tests: `Oban.drain_queue(queue: :reminder, with_scheduled: true)` runs
  every queued reminder however far ahead, in place of Rails'
  `travel_to(start + 2.days)` then `perform_enqueued_jobs`. A reschedule
  in the tests moves the booking 2 h on the same day, not a day later as
  Rails does: each async test owns one working day (booking factory), and
  another day may hold another test's booking.
