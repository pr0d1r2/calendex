# reminder node (Go): choices Rails did not fix

The node spec (`SPEC.md`) is the law and `rails/packs/reminder/README.md`
the binding readings (root C16); this build follows every one of them:
one reminder at exactly `start_at - 24 h` (UTC), none when the booking is
gone, cancelled, or its `start_at - 24 h` is already past when it is
booked or moved (exactly 24 h ahead still gets one, due at once), job
arguments `(id, sequence)`, nothing ever dequeued, queue `reminder`, no
table of its own. These are the choices the Go stack made where neither
said.

- API: `reminder.New(bookings)` over `Bookings` (booking's `Find` and
  `Remind`), which `*booking.Booking` satisfies. `Follow(follower, jobs)`
  is Rails' `Reminder.follow`: it subscribes one `booking.Listener` that
  calls `Schedule` for `booking.Booked` and `booking.Rescheduled` and
  ignores every other name. `Schedule(ctx, tx, jobs, event)` is
  `Reminder.schedule(id)`, reading start and SEQUENCE from the event;
  `AddWorkers(workers)` registers the job's worker. `Lead` = 24 h,
  `Queue` = `"reminder"`, `Args{ID, Sequence}`.
- River needs its client to insert, and the client needs every worker
  before it exists, so `cmd/calendex` builds the node, adds its worker,
  builds River, then calls `Follow(book, jobs)`. `Jobs` is River's
  `InsertTx`: the listener runs inside booking's transaction, so the
  reminder commits with the booking or move, or not at all (root V8).
- The job is River kind and queue `reminder` (go C3: one queue per kind),
  `ScheduledAt` = start - 24 h, 5 attempts (River's default 25 would
  retry for days), River's default backoff, `UniqueOpts{ByArgs: true}`:
  one job per booking and SEQUENCE however often it is queued (root V8).
  Its JSON args are `{"id": …, "sequence": …}`. A reminder that runs
  once the start has passed (a queue held up) sends nothing.
- A stale reminder (no booking, cancelled, started, SEQUENCE moved on,
  or the booking gone between the two reads) completes without error and sends
  nothing, as Rails' `perform` returns; it is not `river.JobCancel`led,
  since nothing is wrong. A read or queue failure is returned, so River
  retries it.
- `Schedule` reads nothing: the event carries start and SEQUENCE. The
  job reads the booking once (`Find`: active, start, SEQUENCE), then
  `Remind(ctx, id, job.ID)` queues booking's two `booking_mail` jobs, one
  per copy, keyed by this job's id: a failed owner copy is retried alone,
  never resending the booker's (root V6, review bug 5), and a retried
  reminder queues no copy twice.
- A listener error (a failed insert) rolls the booking change back and
  fails its request, booking's rule for any listener.
- Tests: the node's tests use an in-memory `Bookings` (go-arch-lint
  refuses reminder → availability, which a real `*booking.Booking` needs
  to name the event type), plus a real River client on the package's
  test database for the queued row (queue, kind, `scheduled_at`, args)
  and for one job run through the registered worker. `cmd/calendex`
  holds the real end-to-end check: a booking POST through the wired
  router leaves a `reminder` job at start - 24 h. The copies go from
  booking's mail job through mail's `DeliverBooking`, tested there; the
  reminder carries no `.ics`.
