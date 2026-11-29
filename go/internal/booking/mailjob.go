package booking

import (
	"calendex/internal/mail"
	"context"
	"fmt"

	"github.com/jackc/pgx/v5"
	"github.com/riverqueue/river"
)

// MailQueue is the mail job's own queue (go C3: one per kind).
const MailQueue = "booking_mail"

// MailArgs is one copy of a booking mail (.:V6, review bug 5): the
// booking, the kind, whom it goes to and the job that queued it (its
// turn, booking:V8). One job per copy, so a copy that fails is retried
// alone, and unique by those four, so a notice or reminder run again
// queues no copy twice. Only the booker's copy carries the sealed token
// (.:V9), only the owner's MeetFailed.
type MailArgs struct {
	ID         int64          `json:"id"                   river:"unique"`
	Notice     mail.Kind      `json:"kind"                 river:"unique"`
	To         mail.Recipient `json:"to"                   river:"unique"`
	Origin     int64          `json:"origin"               river:"unique"`
	Sealed     string         `json:"sealed,omitempty"`
	MeetFailed bool           `json:"meetFailed,omitempty"`
}

// Kind is the job kind, the same name as its queue.
func (MailArgs) Kind() string { return MailQueue }

// InsertOpts puts the job on MailQueue with 5 attempts, unique by its
// tagged args.
func (MailArgs) InsertOpts() river.InsertOpts {
	return river.InsertOpts{Queue: MailQueue, MaxAttempts: noticeAttempts, UniqueOpts: river.UniqueOpts{ByArgs: true}}
}

// mailWorker mails one copy, in its booking's turn: the booking as it
// stands, the /b/:token link in the booker's copy when the sealed token
// opens. A reminder for a booking cancelled or started since sends
// nothing (.:V8); a missing booking cancels the job.
type mailWorker struct {
	river.WorkerDefaults[MailArgs]

	booking *Booking
}

func (w *mailWorker) Work(ctx context.Context, job *river.Job[MailArgs]) error {
	b, args := w.booking, job.Args

	err := b.wait(ctx, args.ID, args.Origin)
	if err != nil {
		return err
	}

	rec, ok, err := b.byID(ctx, args.ID)
	if err != nil {
		return err
	}

	if !ok {
		return river.JobCancel(fmt.Errorf("%w %d", errNoBooking, args.ID)) //nolint:wrapcheck // River reads its own marker.
	}

	if args.Notice == mail.Reminder && (rec.cancelled() || rec.started(b.now())) {
		return nil
	}

	title, err := b.title(ctx, rec.EventTypeID)
	if err != nil {
		return err
	}

	url := ""
	if token, ok := b.sealer.unseal(args.Sealed); ok {
		url = b.link(token)
	}

	booked := mailOf(rec, title, url)
	booked.MeetFailed = args.MeetFailed

	err = b.mailer.DeliverBooking(ctx, args.Notice, booked, args.To)
	if err != nil {
		return fmt.Errorf("booking: mail %s: %w", args.Notice, err)
	}

	return nil
}

// Remind queues the reminder's two copies of the booking with that id,
// their turn the reminder job's id (.:V8, for reminder): unique, so a
// retried reminder queues none twice.
func (b *Booking) Remind(ctx context.Context, id, origin int64) error {
	return b.once(ctx, func(ctx context.Context, tx pgx.Tx) error {
		return b.queueCopies(ctx, tx, MailArgs{ID: id, Notice: mail.Reminder, Origin: origin})
	})
}

// queueCopies queues args for the booker, then for the owner, on tx; the
// sealed token goes in the booker's copy only, MeetFailed in the owner's.
func (b *Booking) queueCopies(ctx context.Context, tx pgx.Tx, args MailArgs) error {
	booker, owner := args, args
	booker.To, booker.MeetFailed = mail.Booker, false
	owner.To, owner.Sealed = mail.Owner, ""

	for _, copied := range []MailArgs{booker, owner} {
		_, err := b.jobs.InsertTx(ctx, tx, copied, nil)
		if err != nil {
			return fmt.Errorf("booking: queue the %s mail: %w", args.Notice, err)
		}
	}

	return nil
}
