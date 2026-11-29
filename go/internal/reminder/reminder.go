package reminder

import (
	"calendex/internal/booking"
	"context"
	"fmt"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/riverqueue/river"
	"github.com/riverqueue/river/rivertype"
)

// Lead is how long before its start a booking's reminder goes (.:V8,
// rails reminder README Reminder::LEAD).
const Lead = 24 * time.Hour

// Bookings is what reminder needs of the booking node (go/internal C1):
// the booking, and its mail queued one job per copy, so a failed copy is
// retried alone (.:V6); *booking.Booking is one.
type Bookings interface {
	Find(ctx context.Context, id int64) (booking.Summary, bool, error)
	Remind(ctx context.Context, id, origin int64) error
}

// Follower announces booking changes inside their transaction;
// *booking.Booking is one.
type Follower interface {
	Follow(listener booking.Listener)
}

// Jobs inserts River jobs in a transaction; *river.Client[pgx.Tx] is one.
// A followed change is not committed yet: the reminder joins its
// transaction, so both commit or neither does (.:V8).
type Jobs interface {
	InsertTx(ctx context.Context, tx pgx.Tx, args river.JobArgs, opts *river.InsertOpts) (
		*rivertype.JobInsertResult, error)
}

// Reminder is the reminder node: it queues one reminder per booking at
// start - 24 h (.:V8) and its job has booking mail it, unless the booking
// was cancelled or moved since (reminder:V1, reminder:V2). Nothing is
// ever dequeued; it has no table of its own.
type Reminder struct {
	bookings Bookings
	now      func() time.Time
}

// New is the reminder node over bookings.
func New(bookings Bookings) *Reminder {
	return &Reminder{bookings: bookings, now: time.Now}
}

// Follow subscribes Schedule to booking's Booked and Rescheduled events,
// queueing on jobs in the change's transaction (rails reminder README
// Reminder.follow, .:V8); call it once at boot. Cancelled needs nothing:
// the job reads the booking when it runs.
func (r *Reminder) Follow(bookings Follower, jobs Jobs) {
	bookings.Follow(func(ctx context.Context, tx pgx.Tx, event booking.Event) error {
		if event.Name != booking.Booked && event.Name != booking.Rescheduled {
			return nil
		}

		return r.Schedule(ctx, tx, jobs, event)
	})
}

// Schedule queues on jobs, in tx, the reminder for the booked or moved
// booking at start - 24 h, carrying its SEQUENCE; nothing when start -
// 24 h is already past (made, or moved, less than 24 h before its start:
// reminder:V1). Exactly 24 h ahead still gets one, due at once.
func (r *Reminder) Schedule(ctx context.Context, tx pgx.Tx, jobs Jobs, event booking.Event) error {
	sendAt := event.StartAt.Add(-Lead)
	if sendAt.Before(r.now()) {
		return nil
	}

	args := Args{ID: event.ID, Sequence: event.Sequence}
	_, err := jobs.InsertTx(ctx, tx, args, &river.InsertOpts{ScheduledAt: sendAt})

	return wrap("queue", err)
}

// wrap names the step that failed; nil stays nil.
func wrap(step string, err error) error {
	if err == nil {
		return nil
	}

	return fmt.Errorf("reminder: %s: %w", step, err)
}
