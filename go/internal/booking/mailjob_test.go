package booking

import (
	"calendex/internal/mail"
	"errors"
	"testing"
	"time"

	"github.com/riverqueue/river"
	"github.com/riverqueue/river/riverdriver/riverpgxv5"
	"github.com/riverqueue/river/rivertype"
)

// mailJob runs the mail worker on args, at that attempt of 5.
func (w *world) mailJob(args MailArgs) error {
	return (&mailWorker{booking: w.b}).Work(w.t.Context(), &river.Job[MailArgs]{
		JobRow: &rivertype.JobRow{Attempt: 1, MaxAttempts: noticeAttempts}, Args: args,
	})
}

func TestTheMailRunsOnItsOwnQueueOncePerCopy(t *testing.T) {
	t.Parallel()

	opts := MailArgs{}.InsertOpts()
	if (MailArgs{}).Kind() != "booking_mail" || opts.Queue != MailQueue || opts.MaxAttempts != 5 ||
		!opts.UniqueOpts.ByArgs {
		t.Fatalf("mail kind %q, opts %+v; want booking_mail, 5 attempts, unique by its args",
			MailArgs{}.Kind(), opts)
	}
}

// .:V6, review bug 5: each copy is its own job, so the owner's copy
// failing and retried never mails the booker again.
func TestARetriedOwnerCopyNeverMailsTheBookerAgain(t *testing.T) {
	w := newWorld(t)
	id, token := w.insert(w.offering, at(9, 0), adaEmail)
	booker := MailArgs{ID: id, Notice: mail.Confirmation, To: mail.Booker, Sealed: w.b.sealer.seal(token)}
	owner := MailArgs{ID: id, Notice: mail.Confirmation, To: mail.Owner, MeetFailed: true}
	w.mailer.ownerErr = errBoom

	err := w.mailJob(booker)
	if err != nil {
		t.Fatal(err)
	}

	err = w.mailJob(owner)
	if !errors.Is(err, errBoom) {
		t.Fatalf("owner copy = %v; want errBoom, so River retries it alone", err)
	}

	w.mailer.ownerErr = nil

	err = w.mailJob(owner)
	if err != nil {
		t.Fatal(err)
	}

	sent := w.mailer.all()
	if len(sent) != 2 || sent[0].to != mail.Booker || sent[0].booking.URL != localBase+"/b/"+token ||
		sent[1].to != mail.Owner || sent[1].booking.URL != "" || !sent[1].booking.MeetFailed {
		t.Fatalf("mailed %+v; want the booker once with the link, the owner once told of the Meet link", sent)
	}
}

func TestAReminderCopyOfAStaleBookingSendsNothing(t *testing.T) {
	w := newWorld(t)
	gone, _ := w.insert(w.offering, at(9, 0), adaEmail)
	w.exec(`UPDATE bookings SET cancelled_at = now() WHERE id = $1`, gone)
	started, _ := w.insert(w.offering, at(11, 0), adaEmail)
	w.b.now = func() time.Time { return at(11, 0) }

	for _, id := range []int64{gone, started} {
		err := w.mailJob(MailArgs{ID: id, Notice: mail.Reminder, To: mail.Booker})
		if err != nil {
			t.Fatal(err)
		}
	}

	if sent := w.mailer.all(); len(sent) != 0 {
		t.Fatalf("mailed %+v; want no reminder for a cancelled or started booking (.:V8)", sent)
	}
}

func TestTheMailJobCancelsForAMissingBookingAndReportsWhatFails(t *testing.T) {
	w := newWorld(t)
	id, _ := w.insert(w.offering, at(9, 0), adaEmail)

	err := w.mailJob(MailArgs{ID: 1 << 40, Notice: mail.Cancel})
	if _, ok := errors.AsType[*river.JobCancelError](err); !ok {
		t.Errorf("mail for no booking = %v; want a cancelled job", err)
	}

	w.mailer.err = errBoom

	err = w.mailJob(MailArgs{ID: id, Notice: mail.Cancel})
	if !errors.Is(err, errBoom) {
		t.Errorf("mail failing = %v; want errBoom", err)
	}

	w.b.hours = brokenHours(t)

	err = w.mailJob(MailArgs{ID: id, Notice: mail.Cancel})
	if err == nil {
		t.Error("mail with availability failing = nil error")
	}

	w.b.db = failingQuery{DB: w.db, match: "FROM bookings"}

	err = w.mailJob(MailArgs{ID: id, Notice: mail.Cancel})
	if !errors.Is(err, errBoom) {
		t.Errorf("mail with the database failing = %v; want errBoom", err)
	}
}

// A mail waits for the notices of its booking queued before its own.
func TestAMailWaitsForAnEarlierNoticeOfItsBooking(t *testing.T) {
	w, pool := committed(t)
	id, _ := w.insert(w.offering, at(9, 0), adaEmail)

	jobs, err := river.NewClient(riverpgxv5.New(pool), &river.Config{})
	if err != nil {
		t.Fatal(err)
	}

	first, err := jobs.Insert(t.Context(), NoticeArgs{ID: id, Notice: mail.Confirmation}, nil)
	if err != nil {
		t.Fatal(err)
	}

	var snooze *river.JobSnoozeError

	err = w.mailJob(MailArgs{ID: id, Notice: mail.Reminder, To: mail.Owner, Origin: first.Job.ID + 1})
	if !errors.As(err, &snooze) || len(w.mailer.all()) != 0 {
		t.Fatalf("a mail behind an unfinished notice = %v; want it snoozed", err)
	}
}

// Reminder's two copies (.:V8): one mail job each, keyed by the reminder
// job, so a retried reminder queues none twice.
func TestRemindQueuesBothCopiesOfTheReminder(t *testing.T) {
	w := newWorld(t)

	err := w.b.Remind(t.Context(), 5, 99)

	mails := w.jobs.queuedMails()
	want := MailArgs{ID: 5, Notice: mail.Reminder, To: mail.Booker, Origin: 99}
	owner := want
	owner.To = mail.Owner

	if err != nil || len(mails) != 2 || mails[0] != want || mails[1] != owner {
		t.Fatalf("Remind = %v, queued %+v; want both reminder copies", err, mails)
	}

	w.jobs.err = errBoom

	err = w.b.Remind(t.Context(), 5, 99)
	if !errors.Is(err, errBoom) {
		t.Fatalf("Remind with the queue failing = %v; want errBoom", err)
	}
}
