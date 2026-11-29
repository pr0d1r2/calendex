package booking

import (
	"calendex/internal/booking/queries"
	"calendex/internal/calendar"
	"calendex/internal/mail"
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/riverqueue/river"
)

// NoticeQueue is the notice job's own queue (go C3: one per kind), named
// as the Rails job's (rails booking README).
const NoticeQueue = "booking_notice"

// noticeAttempts is how many times a notice tries the calendar: 5 in all
// (.:V6, rails booking README).
const noticeAttempts = 5

// turnWait is how long a notice or mail snoozes while an earlier one of
// its booking is unfinished (.:V6: one at a time, in order).
const turnWait = time.Second

// errNoticeKind refuses a kind other than confirmation, reschedule or
// cancel.
var errNoticeKind = errors.New("booking: no notice kind")

// errNoBooking is a notice for a booking that is not there.
var errNoBooking = errors.New("booking: no booking")

// NoticeArgs is the job every committed change enqueues (rails booking
// README): the booking's id, its kind and the raw token sealed, so the
// booker's mail carries the /b/:token link while the token is never
// stored in the clear (.:V9).
type NoticeArgs struct {
	ID     int64     `json:"id"`
	Notice mail.Kind `json:"kind"`
	Sealed string    `json:"sealed"`
}

// Kind is the job kind, the same name as its queue.
func (NoticeArgs) Kind() string { return NoticeQueue }

// InsertOpts puts the job on NoticeQueue with its 5 attempts.
func (NoticeArgs) InsertOpts() river.InsertOpts {
	return river.InsertOpts{Queue: NoticeQueue, MaxAttempts: noticeAttempts}
}

// AddWorkers registers the notice and mail workers, on NoticeQueue and
// MailQueue.
func (b *Booking) AddWorkers(workers *river.Workers) {
	river.AddWorker(workers, &noticeWorker{booking: b})
	river.AddWorker(workers, &mailWorker{booking: b})
}

// noticeWorker brings the owner's calendar in line with a change, then
// queues its mail, one job per copy (.:V6, .:V7, booking:V3):
// confirmation inserts the event (Meet link), reschedule updates it,
// cancel deletes it, each only when there is one. A calendar error
// retries, 2^n seconds after attempt n; after the fifth the mail goes
// anyway, whatever the error was: a confirmation without a Meet link, the
// owner's copy saying so. No calendar connected is no failure: the
// calendar calls answer nil. Notices of one booking run one at a time, in
// the order queued (booking:V8), and a retry repeats no step it finished
// (booking:V9).
type noticeWorker struct {
	river.WorkerDefaults[NoticeArgs]

	booking *Booking
}

// NextRetry waits 2^n seconds after attempt n: 2, 4, 8, 16 (rails
// booking README).
func (*noticeWorker) NextRetry(job *river.Job[NoticeArgs]) time.Time {
	return time.Now().Add(time.Second << job.Attempt)
}

// notice is one run of a notice job: its args, its id (the turn of the
// mail it queues) and whether it is the last attempt.
type notice struct {
	NoticeArgs

	turn int64
	last bool
}

func (w *noticeWorker) Work(ctx context.Context, job *river.Job[NoticeArgs]) error {
	b := w.booking
	n := notice{NoticeArgs: job.Args, turn: job.ID, last: job.Attempt >= job.MaxAttempts}

	err := b.wait(ctx, n.ID, n.turn)
	if err != nil {
		return err
	}

	rec, title, err := b.due(ctx, n.Notice, n.ID)
	if err != nil {
		return err
	}

	if n.Notice == mail.Confirmation {
		return b.confirm(ctx, n, rec, title)
	}

	if n.Notice == mail.Reschedule {
		return b.reschedule(ctx, n, rec, title)
	}

	return b.cancelEvent(ctx, n, rec) // due let only the three kinds through.
}

// wait is nil when it is the turn of a job of the booking with that id:
// no notice or mail of the booking with an earlier turn is unfinished.
// Else River snoozes the job (attempts untouched) and runs it again. The
// order lives in River's own table, so no connection or lock is held
// across a calendar call (booking README).
func (b *Booking) wait(ctx context.Context, id, turn int64) error {
	taken, err := queries.New(b.db).TurnTaken(ctx, queries.TurnTakenParams{
		Kinds: []string{NoticeQueue, MailQueue}, BookingID: id, Turn: turn,
	})
	if err != nil {
		return fmt.Errorf("booking: turn: %w", err)
	}

	if taken {
		return river.JobSnooze(turnWait) //nolint:wrapcheck // River reads its own marker.
	}

	return nil
}

// due is the booking of a notice and its title; an unknown kind or a
// missing booking cancels the job: no retry mends it.
func (b *Booking) due(ctx context.Context, kind mail.Kind, id int64) (record, string, error) {
	if kind != mail.Confirmation && kind != mail.Reschedule && kind != mail.Cancel {
		err := fmt.Errorf("%w %q", errNoticeKind, kind)

		return record{}, "", river.JobCancel(err) //nolint:wrapcheck // River reads its own marker.
	}

	rec, ok, err := b.byID(ctx, id)
	if err != nil {
		return rec, "", err
	}

	if !ok {
		return rec, "", river.JobCancel(fmt.Errorf("%w %d", errNoBooking, id)) //nolint:wrapcheck // as above.
	}

	title, err := b.title(ctx, rec.EventTypeID)

	return rec, title, err
}

// confirm inserts the booking's event, keeps it, then queues the
// confirmation. A booking cancelled before or during the insert keeps no
// event and is confirmed to no one. An event already kept (a retry after
// the mail failed to queue) is not inserted again.
func (b *Booking) confirm(ctx context.Context, n notice, rec record, title string) error {
	if rec.cancelled() {
		return b.dropEvent(ctx, rec)
	}

	failed := false

	if rec.GoogleEventID == "" {
		event, err := b.calendar.InsertEvent(ctx, invite(rec, title))

		switch {
		case err != nil && !n.last:
			return calendarFailed(n.Notice, err)
		case err != nil:
			failed = true
		case event != nil:
			rec.GoogleEventID = event.ID

			cancelled, err := b.keepEvent(ctx, rec.ID, event)
			if err != nil {
				_ = b.calendar.DeleteEvent(ctx, event.ID) // undone, so the retry's insert is the only event.

				return err
			}

			if cancelled {
				return b.dropEvent(ctx, rec)
			}
		}
	}

	return b.queueMail(ctx, n, failed, false)
}

// reschedule moves the booking's event, when there is one, then queues
// the reschedule mail; on the last attempt the mail goes whatever the
// calendar said. A retry after the mail failed to queue sends the same
// PATCH again, which changes nothing.
func (b *Booking) reschedule(ctx context.Context, n notice, rec record, title string) error {
	if rec.GoogleEventID != "" {
		_, err := b.calendar.UpdateEvent(ctx, rec.GoogleEventID, invite(rec, title))
		if err != nil && !n.last {
			return calendarFailed(n.Notice, err)
		}
	}

	return b.queueMail(ctx, n, false, false)
}

// cancelEvent deletes the booking's event, when there is one, then
// forgets its id and queues the cancel mail in one transaction; on the
// last attempt the mail goes whatever the calendar said, the id kept. A
// retry deletes again, and Google's 404 or 410 for an event already gone
// is done (calendar:V6).
func (b *Booking) cancelEvent(ctx context.Context, n notice, rec record) error {
	deleted := false

	if rec.GoogleEventID != "" {
		err := b.calendar.DeleteEvent(ctx, rec.GoogleEventID)
		if err != nil && !n.last {
			return calendarFailed(n.Notice, err)
		}

		deleted = err == nil
	}

	return b.queueMail(ctx, n, false, deleted)
}

// dropEvent deletes the event of a booking cancelled before it was
// confirmed and forgets its id (.:V6: an id is kept only while active);
// nothing without one. A failed delete keeps the id for the retry, or
// for the cancel notice that runs next.
func (b *Booking) dropEvent(ctx context.Context, rec record) error {
	if rec.GoogleEventID == "" {
		return nil
	}

	err := b.calendar.DeleteEvent(ctx, rec.GoogleEventID)
	if err != nil {
		return calendarFailed(mail.Confirmation, err)
	}

	return b.forgetEvent(ctx, b.db, rec.ID)
}

// keepEvent stores the inserted event's id and Meet link (.:V6) and
// reports whether the booking was cancelled meanwhile.
func (b *Booking) keepEvent(ctx context.Context, id int64, event *calendar.Event) (bool, error) {
	cancelled, err := queries.New(b.db).SetEvent(ctx, queries.SetEventParams{
		GoogleEventID: event.ID, MeetUrl: event.MeetURL, Now: b.now().UTC(), ID: id,
	})
	if err != nil {
		return false, fmt.Errorf("booking: keep the event: %w", err)
	}

	return cancelled, nil
}

// forgetEvent clears a deleted event's id.
func (b *Booking) forgetEvent(ctx context.Context, db queries.DBTX, id int64) error {
	err := queries.New(db).ClearEvent(ctx, queries.ClearEventParams{Now: b.now().UTC(), ID: id})
	if err != nil {
		return fmt.Errorf("booking: forget the event: %w", err)
	}

	return nil
}

// queueMail queues the notice's two copies, the event id forgotten first
// when forget, in one transaction: both or neither. Only the booker's
// copy carries the sealed token, only the owner's that the Meet link
// failed.
func (b *Booking) queueMail(ctx context.Context, n notice, meetFailed, forget bool) error {
	return b.once(ctx, func(ctx context.Context, tx pgx.Tx) error {
		if forget {
			err := b.forgetEvent(ctx, tx, n.ID)
			if err != nil {
				return err
			}
		}

		return b.queueCopies(ctx, tx, MailArgs{
			ID: n.ID, Notice: n.Notice, Origin: n.turn, Sealed: n.Sealed, MeetFailed: meetFailed,
		})
	})
}

// calendarFailed names the kind whose calendar call failed.
func calendarFailed(kind mail.Kind, err error) error {
	return fmt.Errorf("booking: calendar %s: %w", kind, err)
}
