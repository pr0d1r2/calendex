package reminder

import (
	"calendex/internal/mail"
	"context"

	"github.com/riverqueue/river"
)

// Queue is the reminder job's own queue and kind (go C3: one per kind),
// named as the Rails job's (rails reminder README).
const Queue = "reminder"

// attempts is how many times a reminder tries: its mail, as the notice's
// calendar call, gets 5 (.:V6), not River's default 25.
const attempts = 5

// Args is the reminder job (rails reminder README): the booking's id and
// its SEQUENCE when the reminder was queued; one job per both (.:V8).
type Args struct {
	ID       int64 `json:"id"`
	Sequence int   `json:"sequence"`
}

// Kind is the job kind, the same name as its queue.
func (Args) Kind() string { return Queue }

// InsertOpts puts the job on Queue with 5 attempts, unique by its args:
// one reminder per booking and SEQUENCE, however often it is queued.
func (Args) InsertOpts() river.InsertOpts {
	return river.InsertOpts{Queue: Queue, MaxAttempts: attempts, UniqueOpts: river.UniqueOpts{ByArgs: true}}
}

// AddWorkers registers the reminder worker; its queue is Queue.
func (r *Reminder) AddWorkers(workers *river.Workers) {
	river.AddWorker(workers, &worker{reminder: r})
}

// worker mails the reminder to booker and owner at start - 24 h (.:V8)
// when the booking is still the one it was queued for: there, active
// (reminder:V1), not started (.:V8: a reminder late past the start is
// pointless) and at the SEQUENCE it had then, which every reschedule
// raises, so a moved booking's old reminder sends nothing, even after a
// move away and back (reminder:V2). A stale reminder ends without error.
type worker struct {
	river.WorkerDefaults[Args]

	reminder *Reminder
}

func (w *worker) Work(ctx context.Context, job *river.Job[Args]) error {
	r := w.reminder

	summary, found, err := r.bookings.Find(ctx, job.Args.ID)
	if err != nil || !found || !summary.Active() || !summary.StartAt.After(r.now()) {
		return wrap("find", err)
	}

	booked, found, err := r.bookings.Mail(ctx, job.Args.ID)
	if err != nil || !found || booked.Sequence != job.Args.Sequence {
		return wrap("read", err)
	}

	return wrap("mail", r.mailer.DeliverBooking(ctx, mail.Reminder, booked))
}
