package booking

import (
	"calendex/internal/calendar"
	"calendex/internal/mail"
	"calendex/internal/testdb"
	"cmp"
	"context"
	"errors"
	"net/http"
	"net/url"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riverqueue/river"
	"github.com/riverqueue/river/riverdriver/riverpgxv5"
	"github.com/riverqueue/river/rivertype"
)

// notice is the job of that kind for a booking, at that attempt of 5,
// its token sealed by w's node.
func (w *world) notice(id int64, kind mail.Kind, token string, attempt int) *river.Job[NoticeArgs] {
	return &river.Job[NoticeArgs]{
		JobRow: &rivertype.JobRow{Attempt: attempt, MaxAttempts: noticeAttempts},
		Args:   NoticeArgs{ID: id, Notice: kind, Sealed: w.b.sealer.seal(token)},
	}
}

// work runs the notice worker on the job.
func (w *world) work(job *river.Job[NoticeArgs]) error {
	return (&noticeWorker{booking: w.b}).Work(w.t.Context(), job)
}

// deliver runs the mail worker once on every mail job queued so far, as
// River would, and answers the copies mailed.
func (w *world) deliver() []sent {
	w.t.Helper()

	for _, args := range w.jobs.queuedMails() {
		err := (&mailWorker{booking: w.b}).Work(w.t.Context(), &river.Job[MailArgs]{
			JobRow: &rivertype.JobRow{Attempt: 1, MaxAttempts: noticeAttempts}, Args: args,
		})
		if err != nil {
			w.t.Fatal("mail job", args, err)
		}
	}

	return w.mailer.all()
}

// workAll runs a first attempt of each kind's notice for the booking, in
// order, or fails the test.
func (w *world) workAll(id int64, token string, kinds ...mail.Kind) {
	w.t.Helper()

	for _, kind := range kinds {
		err := w.work(w.notice(id, kind, token, 1))
		if err != nil {
			w.t.Fatal(kind, err)
		}
	}
}

// awaitMails waits up to 10 s for n copies mailed and answers those sent.
func (w *world) awaitMails(n int) []sent {
	deadline := time.Now().Add(10 * time.Second)
	for len(w.mailer.all()) < n && time.Now().Before(deadline) {
		time.Sleep(20 * time.Millisecond)
	}

	return w.mailer.all()
}

// committed is the spec world committed on the package pool, emptied
// before and after, for what needs real concurrent transactions.
func committed(t *testing.T) (*world, *pgxpool.Pool) {
	t.Helper()

	pool, _ := testdb.Pool(t)
	clean := func() {
		for _, table := range []string{"bookings", "event_types", "availability_rules", "river_job"} {
			_, _ = pool.Exec(context.Background(), "DELETE FROM "+table)
		}
	}

	clean()
	t.Cleanup(clean)

	return worldOn(t, pool), pool
}

func TestTheNoticeRunsOnItsOwnQueueWithFiveAttempts(t *testing.T) {
	t.Parallel()

	opts := NoticeArgs{}.InsertOpts()
	if (NoticeArgs{}).Kind() != "booking_notice" || opts.Queue != NoticeQueue || opts.MaxAttempts != 5 {
		t.Fatalf("notice kind %q, opts %+v; want booking_notice, 5 attempts (rails booking README)",
			NoticeArgs{}.Kind(), opts)
	}
}

func TestTheNoticeWaitsTwoSecondsAfterTheFirstFailureDoublingAfter(t *testing.T) {
	t.Parallel()

	worker := &noticeWorker{}

	for attempt, want := range map[int]time.Duration{1: 2 * time.Second, 2: 4 * time.Second, 4: 16 * time.Second} {
		before := time.Now()
		next := worker.NextRetry(&river.Job[NoticeArgs]{JobRow: &rivertype.JobRow{Attempt: attempt}})

		if wait := next.Sub(before); wait < want || wait > want+time.Second {
			t.Errorf("after attempt %d the wait is %v; want %v", attempt, wait, want)
		}
	}
}

func TestTheNoticeRefusesAnUnknownKindAndAMissingBooking(t *testing.T) {
	w := newWorld(t)
	id, token := w.insert(w.offering, at(9, 0), adaEmail)

	var cancel *river.JobCancelError

	err := w.work(w.notice(id, "reminder", token, 1))
	if !errors.Is(err, errNoticeKind) || !errors.As(err, &cancel) {
		t.Errorf("work(reminder) = %v; want a cancelled job", err)
	}

	err = w.work(w.notice(1<<40, mail.Confirmation, token, 1))
	if !errors.Is(err, errNoBooking) || !errors.As(err, &cancel) {
		t.Errorf("work(no booking) = %v; want a cancelled job", err)
	}

	if len(w.jobs.queuedMails()) != 0 || len(w.cal.calls) != 0 {
		t.Fatal("a refused notice mailed or asked Google")
	}
}

// .:V6, review bug 5: the notice queues one mail job per copy, the
// sealed token only in the booker's.
func TestTheNoticeQueuesOneMailJobPerCopy(t *testing.T) {
	w := newWorld(t)
	id, token := w.insert(w.offering, at(9, 0), adaEmail)
	job := w.notice(id, mail.Confirmation, token, 1)
	job.ID = 77

	err := w.work(job)

	mails := w.jobs.queuedMails()
	if err != nil || len(mails) != 2 ||
		mails[0] != (MailArgs{ID: id, Notice: mail.Confirmation, To: mail.Booker, Origin: 77, Sealed: job.Args.Sealed}) ||
		mails[1] != (MailArgs{ID: id, Notice: mail.Confirmation, To: mail.Owner, Origin: 77}) {
		t.Fatalf("work = %v, queued %+v; want the booker's copy, sealed, then the owner's", err, mails)
	}
}

func TestWithoutAConnectedCalendarTheConfirmationGoesWithTheTokenLink(t *testing.T) {
	w := newWorld(t)
	id, token := w.insert(w.offering, at(9, 0), adaEmail)

	err := w.work(w.notice(id, mail.Confirmation, token, 1))
	if err != nil {
		t.Fatal(err)
	}

	sent := w.deliver()
	if len(sent) != 2 || sent[0].kind != mail.Confirmation || sent[0].booking.URL != "http://localhost:3103/b/"+token ||
		sent[0].booking.MeetURL != "" || sent[0].booking.Title != introName || sent[1].booking.URL != "" ||
		sent[1].booking.MeetFailed {
		t.Fatalf("mailed %+v; want the confirmation, the /b/:token link to the booker, no Meet link, "+
			"no failure told (.:V6, .:V9)", sent)
	}

	if rec := w.record(id); rec.GoogleEventID != "" {
		t.Fatalf("stored event %q; want none without a calendar", rec.GoogleEventID)
	}
}

func TestATokenThatDoesNotOpenMailsWithoutTheLink(t *testing.T) {
	w := newWorld(t)
	id, _ := w.insert(w.offering, at(9, 0), adaEmail)
	job := w.notice(id, mail.Confirmation, "t", 1)
	job.Args.Sealed = "forged"

	err := w.work(job)
	if sent := w.deliver(); err != nil || sent[0].booking.URL != "" {
		t.Fatalf("work = %v, mailed %+v; want no link", err, sent)
	}
}

func TestAConfirmationForABookingCancelledBeforeItRanSendsNothing(t *testing.T) {
	w := newWorld(t)
	id, token := w.insert(w.offering, at(9, 0), adaEmail)
	w.exec(`UPDATE bookings SET cancelled_at = now() WHERE id = $1`, id)

	err := w.work(w.notice(id, mail.Confirmation, token, 1))
	if err != nil || len(w.jobs.queuedMails()) != 0 || len(w.cal.calls) != 0 {
		t.Fatalf("work = %v, queued %v, asked %v; want nothing", err, w.jobs.queuedMails(), w.cal.calls)
	}
}

// .:V6: an event inserted for a booking cancelled meanwhile is deleted,
// its id never kept, and nothing is confirmed.
func TestAConfirmationOfABookingCancelledDuringTheInsertDeletesTheEvent(t *testing.T) {
	w := newWorld(t)
	id, token := w.insert(w.offering, at(9, 0), adaEmail)
	w.cal.event = &calendar.Event{ID: eventID, MeetURL: meetFake}
	w.cal.onInsert = func() { w.exec(`UPDATE bookings SET cancelled_at = now() WHERE id = $1`, id) }

	err := w.work(w.notice(id, mail.Confirmation, token, 1))

	calls := w.cal.eventCalls()
	if err != nil || len(calls) != 2 || calls[1] != "delete "+eventID || w.record(id).GoogleEventID != "" ||
		len(w.jobs.queuedMails()) != 0 {
		t.Fatalf("work = %v, asked %v, kept %q; want insert then delete, no id kept, nothing mailed",
			err, calls, w.record(id).GoogleEventID)
	}
}

// .:V6: when that delete fails, the id is kept and the retry deletes it.
func TestAFailedDeleteOfACancelledBookingsEventIsRetried(t *testing.T) {
	w := newWorld(t)
	id, token := w.insert(w.offering, at(9, 0), adaEmail)
	w.cal.event = &calendar.Event{ID: eventID}
	w.cal.deleteErr = errGoogle
	w.cal.onInsert = func() { w.exec(`UPDATE bookings SET cancelled_at = now() WHERE id = $1`, id) }

	err := w.work(w.notice(id, mail.Confirmation, token, 1))
	if !errors.Is(err, calendar.ErrGoogle) || w.record(id).GoogleEventID != eventID {
		t.Fatalf("work = %v, kept %q; want ErrGoogle and the id kept for the retry", err, w.record(id).GoogleEventID)
	}

	w.cal.deleteErr = nil

	err = w.work(w.notice(id, mail.Confirmation, token, 2))

	calls := w.cal.eventCalls()
	if err != nil || len(calls) != 3 || calls[2] != "delete "+eventID || w.record(id).GoogleEventID != "" {
		t.Fatalf("retry = %v, asked %v; want the delete again, then no id", err, calls)
	}
}

func TestTheConfirmationInsertsTheEventFirstKeepingItsIDAndMeetLink(t *testing.T) {
	w := newWorld(t)
	id, token := w.insert(w.offering, at(9, 0), adaEmail)
	w.cal.event = &calendar.Event{ID: eventID, MeetURL: meetFake}

	err := w.work(w.notice(id, mail.Confirmation, token, 1))
	if err != nil {
		t.Fatal(err)
	}

	rec := w.record(id)
	if rec.GoogleEventID != eventID || rec.MeetURL != meetFake {
		t.Fatalf("stored %q %q; want the event id and Meet link (.:V6)", rec.GoogleEventID, rec.MeetURL)
	}

	if sent := w.deliver(); w.cal.invites[0] != invite(rec, introName) || sent[0].booking.MeetURL != rec.MeetURL {
		t.Fatalf("invited %+v, mailed %+v; want the invite, then the Meet link mailed", w.cal.invites, sent)
	}
}

func TestAnInsertFailureRetriesLaterMailingNothingYet(t *testing.T) {
	w := newWorld(t)
	id, token := w.insert(w.offering, at(9, 0), adaEmail)
	w.cal.eventErr = errGoogle

	for attempt := 1; attempt < noticeAttempts; attempt++ {
		err := w.work(w.notice(id, mail.Confirmation, token, attempt))
		if !errors.Is(err, calendar.ErrGoogle) {
			t.Fatalf("attempt %d = %v; want ErrGoogle, so River retries", attempt, err)
		}
	}

	if len(w.jobs.queuedMails()) != 0 {
		t.Fatal("a failing insert mailed before its last attempt")
	}
}

// .:V6: on the last attempt any calendar error, not only ErrGoogle,
// still ends in the confirmation, without a Meet link, the owner told.
func TestAfterTheFifthFailureTheConfirmationGoesWithoutAMeetLinkWhateverTheError(t *testing.T) {
	for _, failure := range []error{errGoogle, errBoom} {
		t.Run(failure.Error(), func(t *testing.T) {
			w := newWorld(t)
			id, token := w.insert(w.offering, at(9, 0), adaEmail)
			w.cal.eventErr = failure

			err := w.work(w.notice(id, mail.Confirmation, token, noticeAttempts))

			sent := w.deliver()
			if err != nil || len(sent) != 2 || sent[0].booking.MeetURL != "" || sent[0].booking.MeetFailed ||
				!sent[1].booking.MeetFailed || w.record(id).GoogleEventID != "" {
				t.Fatalf("last attempt = %v, mailed %+v; want the confirmation anyway, the owner told", err, sent)
			}
		})
	}
}

// .:V6, review bug 4: an event inserted but not stored is deleted again,
// so the retry's insert leaves one event, never two.
func TestAnEventThatCannotBeStoredIsDeletedBeforeTheRetry(t *testing.T) {
	w := newWorld(t)
	id, token := w.insert(w.offering, at(9, 0), adaEmail)
	w.cal.event = &calendar.Event{ID: eventID}
	w.b.db = failingQuery{DB: w.db, match: "UPDATE bookings"}

	err := w.work(w.notice(id, mail.Confirmation, token, 1))
	if !errors.Is(err, errBoom) {
		t.Fatalf("work with the event update failing = %v; want errBoom", err)
	}

	w.b.db = w.db

	err = w.work(w.notice(id, mail.Confirmation, token, 2))

	calls := w.cal.eventCalls()
	if err != nil || strings.Join(calls, ",") != "insert,delete "+eventID+",insert" ||
		w.record(id).GoogleEventID != eventID {
		t.Fatalf("retry = %v, asked %v; want insert, delete, insert: one event in the end", err, calls)
	}
}

func TestRescheduleMovesAndCancelDeletesTheInsertedEvent(t *testing.T) {
	w := newWorld(t)
	id, token := w.insert(w.offering, at(9, 0), adaEmail)
	w.exec(`UPDATE bookings SET google_event_id = 'evt-1', sequence = 1 WHERE id = $1`, id)

	w.workAll(id, token, mail.Reschedule, mail.Cancel)

	if calls := w.cal.eventCalls(); len(calls) != 2 || calls[0] != "update evt-1" || calls[1] != "delete evt-1" {
		t.Fatalf("asked %v; want update then delete of evt-1 (.:V7)", calls)
	}

	sent := w.deliver()
	if w.record(id).GoogleEventID != "" || len(sent) != 4 || sent[0].kind != mail.Reschedule ||
		sent[0].booking.Sequence != 1 || sent[2].kind != mail.Cancel {
		t.Fatalf("kept %q, mailed %+v; want no id once deleted (.:V6), reschedule with sequence 1, then cancel, "+
			"two copies each", w.record(id).GoogleEventID, sent)
	}
}

func TestNoEventStoredAsksGoogleNothingOnRescheduleOrCancel(t *testing.T) {
	w := newWorld(t)
	id, token := w.insert(w.offering, at(9, 0), adaEmail)

	w.workAll(id, token, mail.Reschedule, mail.Cancel)

	if calls := w.cal.eventCalls(); len(calls) != 0 || len(w.jobs.queuedMails()) != 4 {
		t.Fatalf("asked %v, queued %d; want no call, both copies of both", calls, len(w.jobs.queuedMails()))
	}
}

// .:V6: a reschedule or cancel whose calendar call keeps failing still
// mails on its last attempt, as the confirmation does.
func TestAMoveOrCancelMailsOnTheLastAttemptWhateverTheCalendarSays(t *testing.T) {
	w := newWorld(t)
	id, token := w.insert(w.offering, at(9, 0), adaEmail)
	w.exec(`UPDATE bookings SET google_event_id = 'evt-1' WHERE id = $1`, id)
	w.cal.eventErr = errGoogle

	for _, kind := range []mail.Kind{mail.Reschedule, mail.Cancel} {
		err := w.work(w.notice(id, kind, token, 1))
		if !errors.Is(err, calendar.ErrGoogle) {
			t.Fatalf("%s, attempt 1 = %v; want ErrGoogle, so River retries", kind, err)
		}

		err = w.work(w.notice(id, kind, token, noticeAttempts))
		if err != nil {
			t.Fatalf("%s, last attempt = %v; want the mail anyway", kind, err)
		}
	}

	if w.record(id).GoogleEventID != eventID || len(w.jobs.queuedMails()) != 4 {
		t.Fatalf("kept %q, queued %d; want the undeleted event's id kept, both mails", w.record(id).GoogleEventID,
			len(w.jobs.queuedMails()))
	}
}

// .:V6, review bug 4: a confirmation retried after its mails failed to
// queue inserts nothing again.
func TestAConfirmationRetriedAfterItsMailsFailedInsertsNothingAgain(t *testing.T) {
	w := newWorld(t)
	id, token := w.insert(w.offering, at(9, 0), adaEmail)
	w.cal.event = &calendar.Event{ID: eventID, MeetURL: meetX}
	w.jobs.err = errBoom

	err := w.work(w.notice(id, mail.Confirmation, token, 1))
	if !errors.Is(err, errBoom) {
		t.Fatalf("work with the mail queue failing = %v; want errBoom, so River retries", err)
	}

	w.jobs.err = nil

	err = w.work(w.notice(id, mail.Confirmation, token, 2))
	if sent := w.deliver(); err != nil || len(w.cal.eventCalls()) != 1 || sent[0].booking.MeetURL != meetX {
		t.Fatalf("retry = %v, asked %v; want one insert in all, the Meet link mailed", err, w.cal.eventCalls())
	}
}

func TestTheNoticeReportsWhatItCannotRead(t *testing.T) {
	w := newWorld(t)
	id, token := w.insert(w.offering, at(9, 0), adaEmail)

	w.b.hours = brokenHours(t)

	err := w.work(w.notice(id, mail.Confirmation, token, 1))
	if err == nil {
		t.Error("work with availability failing = nil error")
	}

	w.b.db = failingQuery{DB: w.db, match: "FROM bookings"}

	err = w.work(w.notice(id, mail.Confirmation, token, 1))
	if !errors.Is(err, errBoom) {
		t.Errorf("work with the booking unreadable = %v; want errBoom", err)
	}
}

func TestACancelThatCannotForgetItsEventFails(t *testing.T) {
	w := newWorld(t)
	id, token := w.insert(w.offering, at(9, 0), adaEmail)
	w.exec(`UPDATE bookings SET google_event_id = 'evt-1' WHERE id = $1`, id)
	w.b.db = failingExec{DB: w.db, match: "google_event_id = NULL"}

	err := w.work(w.notice(id, mail.Cancel, token, 1))
	if !errors.Is(err, errBoom) || len(w.jobs.queuedMails()) != 0 {
		t.Fatalf("work = %v; want errBoom, nothing queued", err)
	}
}

// .:V6, review bug 3: notice jobs of one booking run one at a time, in
// the order they were queued: a later one snoozes while an earlier one,
// or a mail it queued, is unfinished; another booking's never waits.
func TestANoticeWaitsForAnEarlierOneOfItsBooking(t *testing.T) {
	w, pool := committed(t)
	id, token := w.insert(w.offering, at(9, 0), adaEmail)
	other, _ := w.insert(w.offering, at(11, 0), "b@example.com")

	jobs, err := river.NewClient(riverpgxv5.New(pool), &river.Config{})
	if err != nil {
		t.Fatal(err)
	}

	first, err := jobs.Insert(t.Context(), NoticeArgs{ID: id, Notice: mail.Confirmation}, nil)
	if err != nil {
		t.Fatal(err)
	}

	later := w.notice(id, mail.Cancel, token, 1)
	later.ID = first.Job.ID + 1

	var snooze *river.JobSnoozeError

	err = w.work(later)
	if !errors.As(err, &snooze) || len(w.cal.calls) != 0 || len(w.jobs.queuedMails()) != 0 {
		t.Fatalf("a later notice = %v; want it snoozed, nothing done", err)
	}

	elsewhere := w.notice(other, mail.Cancel, token, 1)
	elsewhere.ID = later.ID

	itself := w.notice(id, mail.Confirmation, token, 1)
	itself.ID = first.Job.ID

	err = errors.Join(w.work(elsewhere), w.work(itself))
	if err != nil {
		t.Fatalf("another booking's notice, then the earliest = %v; want both run", err)
	}

	_, _ = pool.Exec(t.Context(), `UPDATE river_job SET state = 'completed', finalized_at = now() WHERE id = $1`,
		first.Job.ID)

	_, err = jobs.Insert(t.Context(), MailArgs{ID: id, Notice: mail.Confirmation, To: mail.Owner, Origin: first.Job.ID},
		nil)
	if err != nil {
		t.Fatal(err)
	}

	err = w.work(later)
	if !errors.As(err, &snooze) {
		t.Fatalf("a later notice while the earlier one's mail waits = %v; want it snoozed", err)
	}
}

func TestANoticeFailsWhenItCannotReadTheQueue(t *testing.T) {
	w := newWorld(t)
	id, token := w.insert(w.offering, at(9, 0), adaEmail)
	w.b.db = failingQuery{DB: w.db, match: "river_job"}

	err := w.work(w.notice(id, mail.Confirmation, token, 1))
	if !errors.Is(err, errBoom) {
		t.Fatalf("work with the queue unreadable = %v; want errBoom", err)
	}
}

// The insert-then-confirm job end to end (.:V6): a booking POST commits
// with its job, a running River client on the notice and mail queues
// picks it up, inserts the event and confirms, one mail job per copy.
func TestABookedSlotIsConfirmedByTheRunningNoticeQueue(t *testing.T) {
	w, pool := committed(t)
	w.cal.event = &calendar.Event{ID: eventID, MeetURL: meetFake}

	workers := river.NewWorkers()
	w.b.AddWorkers(workers)

	jobs, err := river.NewClient(riverpgxv5.New(pool), &river.Config{
		Queues: map[string]river.QueueConfig{
			NoticeQueue: {MaxWorkers: 1}, MailQueue: {MaxWorkers: 2},
		},
		Workers: workers, FetchCooldown: 20 * time.Millisecond, FetchPollInterval: 50 * time.Millisecond,
	})
	if err != nil {
		t.Fatal(err)
	}

	w.b.UseJobs(jobs)

	err = jobs.Start(t.Context())
	if err != nil {
		t.Fatal(err)
	}

	t.Cleanup(func() { _ = jobs.Stop(context.Background()) })

	resp := serve(t, w.b, pool, jobs).post("/intro-30/bookings", bookForm(at(9, 0), adaEmail))
	if resp.code != http.StatusSeeOther {
		t.Fatalf("POST = %d %s", resp.code, resp.body)
	}

	sent := w.awaitMails(2)
	if len(sent) != 2 || sent[0].booking.MeetURL != meetFake || w.cal.eventCalls()[0] != "insert" {
		t.Fatalf("mailed %+v after %v; want both copies after the insert, with the Meet link", sent, w.cal.calls)
	}

	links := map[mail.Recipient]string{sent[0].to: sent[0].booking.URL, sent[1].to: sent[1].booking.URL}
	if links[mail.Booker] != localBase+resp.loc || links[mail.Owner] != "" {
		t.Fatalf("copies link %v; want the /b/:token link in the booker's only", links)
	}
}

// Smoke, against the real fake Google (Rails calendar B1): the owner
// connects through its authorize redirect, then a booking reads its busy
// times, inserts the event with a Meet link, moves it and deletes it.
func TestSmokeBookRescheduleCancelThroughTheRealFakeGoogle(t *testing.T) {
	w := newWorld(t)
	base := cmp.Or(os.Getenv("GOOGLE_API_BASE"), calendar.DefaultGoogleBase)
	cal := calendar.New(calendar.Config{
		APIBase: base, OAuthBase: cmp.Or(os.Getenv("GOOGLE_OAUTH_BASE"), calendar.DefaultGoogleBase),
		ClientID: calendar.DefaultClientID, ClientSecret: calendar.DefaultClientSecret,
		RedirectURI: "http://localhost:3103/oauth/callback", SecretKey: "booking-smoke",
	}, w.db)
	w.b.calendar = cal

	b := serve(t, w.b, w.db, w.jobs, cal.Routes())
	b.signIn(w.db)
	connectThroughFakeGoogle(t, b)

	if page := b.get("/intro-30?week=2026-12-07"); page.has("google-notice") || !page.has(slotID(at(9, 0))) {
		t.Fatalf("slot page with the real fake Google = %s", page.body)
	}

	resp := b.post("/intro-30/bookings", bookForm(at(9, 0), adaEmail))
	id, token := mustID(t, w, resp.loc), strings.TrimPrefix(resp.loc, "/b/")

	err := w.work(w.notice(id, mail.Confirmation, token, 1))
	if err != nil {
		t.Fatal("confirmation through the fake Google:", err)
	}

	if rec := w.record(id); rec.GoogleEventID == "" || !strings.HasPrefix(rec.MeetURL, "https://meet.google.com/") {
		t.Fatalf("stored %q %q; want the fake's event and Meet link", rec.GoogleEventID, rec.MeetURL)
	}

	for _, kind := range []mail.Kind{mail.Reschedule, mail.Cancel} {
		err := w.work(w.notice(id, kind, token, 1))
		if err != nil {
			t.Fatal(kind, "through the fake Google:", err)
		}
	}

	failing := w.eventType("fail", "[fail] call", 0, 0, `[]`)
	failed, _ := w.insert(failing, at(12, 0), "b@example.com")

	err = w.work(w.notice(failed, mail.Confirmation, "t", 1))
	if !errors.Is(err, calendar.ErrGoogle) {
		t.Fatalf("an insert the fake fails = %v; want ErrGoogle", err)
	}
}

// connectThroughFakeGoogle follows the connect redirect to the fake
// Google's authorize endpoint and its redirect back to the callback.
func connectThroughFakeGoogle(t *testing.T, b *browser) {
	t.Helper()

	authorize := b.get("/admin/calendar/connect").loc
	req, _ := http.NewRequestWithContext(t.Context(), http.MethodGet, authorize, nil)

	resp, err := b.client.Do(req)
	if err != nil {
		t.Fatalf("GET %s: %v; is the fake Google up?", authorize, err)
	}

	_ = resp.Body.Close()
	back, _ := url.Parse(resp.Header.Get("Location"))

	if done := b.get(back.RequestURI()); done.code != http.StatusSeeOther {
		t.Fatalf("callback %s = %d %s", back, done.code, done.body)
	}
}
