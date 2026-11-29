package booking

import (
	"calendex/internal/booking/queries"
	"calendex/internal/calendar"
	"calendex/internal/mail"
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/riverqueue/river"
)

// NoticeQueue is the notice job's own queue (go C3: one per kind), named
// as the Rails job's (rails booking README).
const NoticeQueue = "booking_notice"

// noticeAttempts is how many times a notice tries the calendar: 5 in all
// (.:V6, rails booking README).
const noticeAttempts = 5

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

// AddWorkers registers the notice worker; its queue is NoticeQueue.
func (b *Booking) AddWorkers(workers *river.Workers) {
	river.AddWorker(workers, &noticeWorker{booking: b})
}

// noticeWorker brings the owner's calendar in line with a committed
// change, then mails booker and owner (.:V6, .:V7, booking:V3):
// confirmation inserts the event (Meet link) then confirms; reschedule
// updates the event, cancel deletes it, each only when an event id is
// stored. A calendar.ErrGoogle retries, 2^n seconds after attempt n;
// after the fifth the mail goes anyway, without a Meet link, and the
// owner's copy says so. No calendar connected is no failure: the calendar
// calls answer nil.
type noticeWorker struct {
	river.WorkerDefaults[NoticeArgs]

	booking *Booking
}

// NextRetry waits 2^n seconds after attempt n: 2, 4, 8, 16 (rails
// booking README).
func (*noticeWorker) NextRetry(job *river.Job[NoticeArgs]) time.Time {
	return time.Now().Add(time.Second << job.Attempt)
}

func (w *noticeWorker) Work(ctx context.Context, job *river.Job[NoticeArgs]) error {
	b := w.booking
	kind := job.Args.Notice

	rec, title, due, err := b.due(ctx, kind, job.Args.ID)
	if !due {
		return err
	}

	rec, err = b.sync(ctx, kind, rec, title)
	if err != nil && (!errors.Is(err, calendar.ErrGoogle) || job.Attempt < job.MaxAttempts) {
		return err
	}

	return b.notify(ctx, kind, rec, title, job.Args.Sealed)
}

// due is the booking of a notice and its title when the notice is to
// run; false with nil for a confirmation of a booking cancelled before
// the job ran (nothing to confirm), false with the error otherwise. An
// unknown kind or a missing booking cancels the job: no retry mends it.
func (b *Booking) due(ctx context.Context, kind mail.Kind, id int64) (record, string, bool, error) {
	if kind != mail.Confirmation && kind != mail.Reschedule && kind != mail.Cancel {
		err := fmt.Errorf("%w %q", errNoticeKind, kind)

		return record{}, "", false, river.JobCancel(err) //nolint:wrapcheck // River reads its own marker.
	}

	rec, ok, err := b.byID(ctx, id)
	if err != nil {
		return rec, "", false, err
	}

	if !ok {
		return rec, "", false, river.JobCancel(fmt.Errorf("%w %d", errNoBooking, id)) //nolint:wrapcheck // as above.
	}

	if kind == mail.Confirmation && rec.cancelled() {
		return rec, "", false, nil
	}

	title, err := b.title(ctx, rec.EventTypeID)

	return rec, title, err == nil, err
}

// sync runs the kind's calendar call and is the booking as it then
// stands. A confirmation whose event is already stored (a retry after
// its mail failed) inserts nothing again.
func (b *Booking) sync(ctx context.Context, kind mail.Kind, rec record, title string) (record, error) {
	var err error

	switch {
	case kind == mail.Confirmation && rec.GoogleEventID == "":
		var event *calendar.Event

		event, err = b.calendar.InsertEvent(ctx, invite(rec, title))
		if err == nil && event != nil {
			rec.GoogleEventID, rec.MeetURL = event.ID, event.MeetURL
			err = b.keepEvent(ctx, rec)
		}
	case kind == mail.Reschedule && rec.GoogleEventID != "":
		_, err = b.calendar.UpdateEvent(ctx, rec.GoogleEventID, invite(rec, title))
	case kind == mail.Cancel && rec.GoogleEventID != "":
		err = b.calendar.DeleteEvent(ctx, rec.GoogleEventID)
	}

	if err != nil {
		return rec, fmt.Errorf("booking: calendar %s: %w", kind, err)
	}

	return rec, nil
}

// keepEvent stores the inserted event's id and Meet link (.:V6).
func (b *Booking) keepEvent(ctx context.Context, rec record) error {
	_, err := queries.New(b.db).SetEvent(ctx, queries.SetEventParams{
		GoogleEventID: rec.GoogleEventID, MeetUrl: rec.MeetURL, Now: b.now().UTC(), ID: rec.ID,
	})
	if err != nil {
		return fmt.Errorf("booking: keep the event: %w", err)
	}

	return nil
}

// notify mails the kind for the booking to booker and owner; only the
// booker's copy carries the /b/:token link, when the sealed token opens.
func (b *Booking) notify(ctx context.Context, kind mail.Kind, rec record, title, sealed string) error {
	url := ""
	if token, ok := b.sealer.unseal(sealed); ok {
		url = b.link(token)
	}

	err := b.mailer.DeliverBooking(ctx, kind, mailOf(rec, title, url))
	if err != nil {
		return fmt.Errorf("booking: mail %s: %w", kind, err)
	}

	return nil
}
