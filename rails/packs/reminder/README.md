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

- Reminder follows booking's committed events (`Booking::EVENTS`):
  `booked.booking` and `rescheduled.booking` queue a reminder;
  `cancelled.booking` needs nothing. Rails `ActiveSupport::Notifications`
  subscribed once after boot; Phoenix and Go use booking's equivalent.
- Nothing is ever dequeued. The job's arguments are `(booking id,
  sequence)`, the booking's SEQUENCE when it was queued. When it runs it
  sends only if the booking still exists, is active, and its SEQUENCE is
  unchanged. Every reschedule raises SEQUENCE (booking README), so the old
  reminder sends nothing, even after a move away and back to the same start
  (a start-only check would mail twice then).
- One job class, queue `reminder`, Solid Queue `set(wait_until:)` (Oban
  `scheduled_at`, River `ScheduledAt`). No retry policy beyond the stack's
  default; no table of its own.

## Public API (Rails)

- `Reminder.schedule(id)`: queues the reminder for that booking, or
  nothing (no booking, cancelled, `start - 24 h` past).
- `Reminder.follow`: subscribes `schedule` to `Reminder::FOLLOWED` (booked,
  rescheduled); called once from the pack initializer.
- `Reminder::LEAD` = 24 hours.
