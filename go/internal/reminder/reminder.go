package reminder

import (
	"calendex/internal/booking"
	"calendex/internal/mail"
	"context"
	"fmt"
	"time"

	"github.com/riverqueue/river"
	"github.com/riverqueue/river/rivertype"
)

// Lead is how long before its start a booking's reminder goes (.:V8,
// rails reminder README Reminder::LEAD).
const Lead = 24 * time.Hour

// Bookings is what reminder reads of the booking node (go/internal C1);
// *booking.Booking is one.
type Bookings interface {
	Find(ctx context.Context, id int64) (booking.Summary, bool, error)
	Mail(ctx context.Context, id int64) (mail.Booking, bool, error)
}

// Follower announces committed booking changes; *booking.Booking is one.
type Follower interface {
	Follow(listener booking.Listener)
}

// Mailer sends the reminder to booker and owner; *mail.Mailer is one.
type Mailer interface {
	DeliverBooking(ctx context.Context, kind mail.Kind, booking mail.Booking) error
}

// Jobs inserts River jobs; *river.Client[pgx.Tx] is one. A followed
// change is already committed, so the insert needs no transaction.
type Jobs interface {
	Insert(ctx context.Context, args river.JobArgs, opts *river.InsertOpts) (*rivertype.JobInsertResult, error)
}

// Reminder is the reminder node: it queues one reminder per booking at
// start - 24 h (.:V8) and its job mails it, unless the booking was
// cancelled or moved since (reminder:V1, reminder:V2). Nothing is ever
// dequeued; it has no table of its own.
type Reminder struct {
	bookings Bookings
	mailer   Mailer
	now      func() time.Time
}

// New is the reminder node reading bookings and mailing with mailer.
func New(bookings Bookings, mailer Mailer) *Reminder {
	return &Reminder{bookings: bookings, mailer: mailer, now: time.Now}
}

// Follow subscribes Schedule to booking's Booked and Rescheduled events,
// queueing on jobs (rails reminder README Reminder.follow); call it once
// at boot. Cancelled needs nothing: the job reads the booking when it
// runs.
func (r *Reminder) Follow(bookings Follower, jobs Jobs) {
	bookings.Follow(func(ctx context.Context, event booking.Event) error {
		if event.Name != booking.Booked && event.Name != booking.Rescheduled {
			return nil
		}

		return r.Schedule(ctx, jobs, event.ID)
	})
}

// Schedule queues on jobs the reminder for the booking with that id at
// start - 24 h, carrying its SEQUENCE; nothing for no booking, a
// cancelled one, or one whose start - 24 h is already past (made, or
// moved, less than 24 h before its start: reminder:V1). Exactly 24 h
// ahead still gets one, due at once.
func (r *Reminder) Schedule(ctx context.Context, jobs Jobs, id int64) error {
	summary, found, err := r.bookings.Find(ctx, id)
	if err != nil || !found || !summary.Active() {
		return wrap("find", err)
	}

	sendAt := summary.StartAt.Add(-Lead)
	if sendAt.Before(r.now()) {
		return nil
	}

	booked, found, err := r.bookings.Mail(ctx, id)
	if err != nil || !found {
		return wrap("read", err)
	}

	_, err = jobs.Insert(ctx, Args{ID: id, Sequence: booked.Sequence}, &river.InsertOpts{ScheduledAt: sendAt})

	return wrap("queue", err)
}

// wrap names the step that failed; nil stays nil.
func wrap(step string, err error) error {
	if err == nil {
		return nil
	}

	return fmt.Errorf("reminder: %s: %w", step, err)
}
