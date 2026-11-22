# reminder node (Go): choices Rails did not fix

The node spec (`SPEC.md`) is the law and `rails/packs/reminder/README.md`
the binding readings (root C16); this build follows every one of them:
one reminder at exactly `start_at - 24 h` (UTC), none when the booking is
gone, cancelled, or its `start_at - 24 h` is already past when it is
booked or moved (exactly 24 h ahead still gets one, due at once), job
arguments `(id, sequence)`, nothing ever dequeued, queue `reminder`, no
table of its own. These are the choices the Go stack made where neither
said.

- API: `reminder.New(bookings, mailer)` over `Bookings` (booking's
  `Find` and `Mail`) and `Mailer` (`DeliverBooking`), which
  `*booking.Booking` and `*mail.Mailer` satisfy. `Follow(follower, jobs)`
  is Rails' `Reminder.follow`: it subscribes one `booking.Listener` that
  calls `Schedule` for `booking.Booked` and `booking.Rescheduled` and
  ignores every other name. `Schedule(ctx, jobs, id)` is
  `Reminder.schedule(id)`; `AddWorkers(workers)` registers the job's
  worker. `Lead` = 24 h, `Queue` = `"reminder"`, `Args{ID, Sequence}`.
- River needs its client to insert, and the client needs every worker
  before it exists, so `cmd/calendex` builds the node, adds its worker,
  builds River, then calls `Follow(book, jobs)`. `Jobs` is River's
  plain `Insert`: the listener runs after booking's commit, so there is
  no transaction to join (booking's own notice uses `InsertTx`).
- The job is River kind and queue `reminder` (go C3: one queue per kind),
  `ScheduledAt` = start - 24 h; River's default attempts and backoff
  stand. Its JSON args are `{"id": …, "sequence": …}`.
- A stale reminder (no booking, cancelled, SEQUENCE moved on, or the
  booking gone between the two reads) completes without error and sends
  nothing, as Rails' `perform` returns; it is not `river.JobCancel`led,
  since nothing is wrong. A read or mail failure is returned, so River
  retries it.
- The SEQUENCE is read with booking's `Mail` (the `mail.Booking` it
  carries), as Rails reads `Booking.mail(id).sequence`; `Summary` has
  none. So `Schedule` and the job each read the booking twice (`Find`
  for active and start, `Mail` for SEQUENCE and the mail).
- A listener error (a failed read or insert) fails the booking request
  after its commit, booking's rule for any listener, as a raising Rails
  subscriber does.
- Tests: the node's tests use an in-memory `Bookings` (go-arch-lint
  refuses reminder → availability, which a real `*booking.Booking` needs
  to name the event type), plus a real River client on the package's
  test database for the queued row (queue, kind, `scheduled_at`, args)
  and for one job run through the registered worker. `cmd/calendex`
  holds the real end-to-end check: a booking POST through the wired
  router leaves a `reminder` job at start - 24 h. The mail itself goes
  to booker then owner in mail's `DeliverBooking`, tested there; the
  reminder carries no `.ics`.
