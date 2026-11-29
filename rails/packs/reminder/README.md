# reminder pack: choices the other builds copy

The node spec (`SPEC.md`) is the law; these are the readings the Rails build
chose where it was silent. Phoenix and Go copy them so the three builds
send the same reminders.

## When

- One reminder per booking, at exactly `start_at - 24 h` (UTC), mailed with
  `Mailing.deliver(:reminder, Booking.mail(id))`: one message to the booker,
  one to the owner, no `.ics` (mail README).
- "Made less than 24 h before start" (root V8) reads as: when the booking
  is booked or rescheduled, `start_at - 24 h` is already past. Exactly
  24 h ahead still gets one (sent at once). A reschedule to less than 24 h
  ahead therefore leaves the booking with no reminder at all.

## How

- Reminder follows booking's events (`Booking::EVENTS`), announced inside
  each write's transaction: `booked.booking` and `rescheduled.booking`
  queue a reminder in that transaction (root V8, B1), so the write and its
  reminder commit together or not at all; `cancelled.booking` needs
  nothing. Rails `ActiveSupport::Notifications` subscribed once after
  boot, `enqueue_after_transaction_commit` off for the job; Phoenix and Go
  use booking's equivalent.
- One reminder per booking and SEQUENCE: the job's arguments are
  `(booking id, sequence, start_at)`, taken from the event's payload, never
  re-read from the row. Each write has its own SEQUENCE (booking V7 takes
  it from the locked row), so two racing reschedules queue one reminder
  each, and only the one whose SEQUENCE is still current sends (B2).
- Nothing is ever dequeued. When it runs, the job sends only if the
  booking still exists, is active, its SEQUENCE is unchanged, and its
  start has not passed (a queue that ran late sends nothing, root V8).
  Every reschedule raises SEQUENCE (booking README), so the old reminder
  sends nothing, even after a move away and back to the same start (a
  start-only check would mail twice then).
- One job class, queue `reminder`, Solid Queue `set(wait_until:)` (Oban
  `scheduled_at`, River `ScheduledAt`). No retry policy beyond the stack's
  default; no table of its own.

## Public API (Rails)

- `Reminder.schedule(id:, sequence:, start_at:)`: queues the reminder for
  that booking at that SEQUENCE and start, or nothing (`start - 24 h`
  past).
- `Reminder.follow`: subscribes `schedule` to `Reminder::FOLLOWED` (booked,
  rescheduled); called once from the pack initializer.
- `Reminder::LEAD` = 24 hours.
