# reminder node: Phoenix choices

The node spec (`SPEC.md`) is the law and `rails/packs/reminder/README.md`
holds the readings every build copies (root C16). This file records only
what the Phoenix build had to choose where Rails did not already fix it.

- Public API (the facade `Calendex.Reminder`): `schedule(id, now)` →
  `{:ok, job}` or `:none` (no booking, cancelled, `start - 24 h` before
  `now`); `follow/0`; `followed/0` (Rails `FOLLOWED`: `[:booked,
  :rescheduled]`); `lead/0` = 86 400 s (Rails `LEAD`). `schedule/2`
  takes `now`, so tests need no clock stub; the follower passes
  `DateTime.utc_now/0`.
- Following: `follow/0` registers one follower, `"calendex-reminder"`,
  with `Calendex.Booking.follow/2`; `Calendex.Application.start/2` calls
  it before starting the supervisor (Rails: the pack initializer's
  `after_initialize`). A second call replaces it, where Rails would
  subscribe twice. Booking runs it inside the write's transaction, so
  the reminder job commits with the booking or move, or not at all
  (.:V8, B1); it used to be a `:telemetry` handler after the commit,
  whose errors were only logged (`:telemetry` detaches a handler that
  raises) and the reminder lost. Oban's `{:error, _}` now raises in
  booking's `announce/2` and rolls the write back (a 500).
- Job: `Calendex.Reminder.ReminderJob`, Oban queue `reminder` (limit 3,
  as the other queues), args `%{"id", "sequence"}` (Rails' positional
  `(id, sequence)`), `scheduled_at: start - 24 h` (UTC), Oban's default
  `max_attempts` (20) and backoff, as Rails keeps Solid Queue's default.
  A refused mail raises `Swoosh.DeliveryError` (mail README), so Oban
  retries it. Unique on `id` and `sequence`, any state, `period:
  :infinity` (.:V8): two racing moves once queued two reminders of one
  SEQUENCE (booking B7). Every booked or rescheduled change queues one;
  only the one whose SEQUENCE matches sends, and none once the start has
  passed (a job run late).
- The SEQUENCE a job carries is read through `Calendex.Booking.mail/1`
  (booking's summary has none), as Rails reads `Booking.mail(id).sequence`.
- Tests: `Oban.drain_queue(queue: :reminder, with_scheduled: true)` runs
  every queued reminder however far ahead, in place of Rails'
  `travel_to(start + 2.days)` then `perform_enqueued_jobs`. A reschedule
  in the tests moves the booking 2 h on the same day, not a day later as
  Rails does: each async test owns one working day (booking factory), and
  another day may hold another test's booking.
