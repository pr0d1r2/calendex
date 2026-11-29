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

	if len(w.mailer.all()) != 0 || len(w.cal.calls) != 0 {
		t.Fatal("a refused notice mailed or asked Google")
	}
}

func TestWithoutAConnectedCalendarTheConfirmationGoesWithTheTokenLink(t *testing.T) {
	w := newWorld(t)
	id, token := w.insert(w.offering, at(9, 0), adaEmail)

	err := w.work(w.notice(id, mail.Confirmation, token, 1))
	if err != nil {
		t.Fatal(err)
	}

	sent := w.mailer.all()
	if len(sent) != 1 || sent[0].kind != mail.Confirmation || sent[0].booking.URL != "http://localhost:3103/b/"+token ||
		sent[0].booking.MeetURL != "" || sent[0].booking.Title != introName {
		t.Fatalf("mailed %+v; want the confirmation, the /b/:token link, no Meet link (.:V6, .:V9)", sent)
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
	if err != nil || w.mailer.all()[0].booking.URL != "" {
		t.Fatalf("work = %v, mailed %+v; want no link", err, w.mailer.all())
	}
}

func TestAConfirmationForABookingCancelledBeforeItRanSendsNothing(t *testing.T) {
	w := newWorld(t)
	id, token := w.insert(w.offering, at(9, 0), adaEmail)
	w.exec(`UPDATE bookings SET cancelled_at = now() WHERE id = $1`, id)

	err := w.work(w.notice(id, mail.Confirmation, token, 1))
	if err != nil || len(w.mailer.all()) != 0 ||
		len(w.cal.calls) != 0 {
		t.Fatalf("work = %v, mailed %v, asked %v; want nothing", err, w.mailer.all(), w.cal.calls)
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

	if w.cal.invites[0] != invite(rec, introName) || w.mailer.all()[0].booking.MeetURL != rec.MeetURL {
		t.Fatalf("invited %+v, mailed %+v; want the invite, then the Meet link mailed", w.cal.invites, w.mailer.all())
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

	if len(w.mailer.all()) != 0 {
		t.Fatal("a failing insert mailed before its last attempt")
	}
}

func TestAfterTheFifthFailureTheConfirmationGoesWithoutAMeetLink(t *testing.T) {
	w := newWorld(t)
	id, token := w.insert(w.offering, at(9, 0), adaEmail)
	w.cal.eventErr = errGoogle

	err := w.work(w.notice(id, mail.Confirmation, token, noticeAttempts))

	sent := w.mailer.all()
	if err != nil || len(sent) != 1 || sent[0].booking.MeetURL != "" || w.record(id).GoogleEventID != "" {
		t.Fatalf("last attempt = %v, mailed %+v; want the confirmation anyway, no Meet link (.:V6)", err, sent)
	}
}

func TestAnErrorOtherThanGoogleIsNeverMailedThrough(t *testing.T) {
	w := newWorld(t)
	id, token := w.insert(w.offering, at(9, 0), adaEmail)
	w.cal.eventErr = errBoom

	err := w.work(w.notice(id, mail.Confirmation, token, noticeAttempts))
	if !errors.Is(err, errBoom) ||
		len(w.mailer.all()) != 0 {
		t.Fatalf("work = %v; want errBoom, nothing mailed", err)
	}
}

func TestRescheduleMovesAndCancelDeletesTheInsertedEvent(t *testing.T) {
	w := newWorld(t)
	id, token := w.insert(w.offering, at(9, 0), adaEmail)
	w.exec(`UPDATE bookings SET google_event_id = 'evt-1', sequence = 1 WHERE id = $1`, id)

	for _, kind := range []mail.Kind{mail.Reschedule, mail.Cancel} {
		err := w.work(w.notice(id, kind, token, 1))
		if err != nil {
			t.Fatal(kind, err)
		}
	}

	if calls := w.cal.eventCalls(); len(calls) != 2 || calls[0] != "update evt-1" || calls[1] != "delete evt-1" {
		t.Fatalf("asked %v; want update then delete of evt-1 (.:V7)", calls)
	}

	if sent := w.mailer.all(); len(sent) != 2 || sent[0].kind != mail.Reschedule || sent[0].booking.Sequence != 1 ||
		sent[1].kind != mail.Cancel {
		t.Fatalf("mailed %+v; want reschedule with sequence 1, then cancel", sent)
	}
}

func TestNoEventStoredAsksGoogleNothingOnRescheduleOrCancel(t *testing.T) {
	w := newWorld(t)
	id, token := w.insert(w.offering, at(9, 0), adaEmail)

	for _, kind := range []mail.Kind{mail.Reschedule, mail.Cancel} {
		err := w.work(w.notice(id, kind, token, 1))
		if err != nil {
			t.Fatal(kind, err)
		}
	}

	if calls := w.cal.eventCalls(); len(calls) != 0 || len(w.mailer.all()) != 2 {
		t.Fatalf("asked %v, mailed %d; want no call, both mails", calls, len(w.mailer.all()))
	}
}

func TestAConfirmationRetriedAfterItsMailFailedInsertsNothingAgain(t *testing.T) {
	w := newWorld(t)
	id, token := w.insert(w.offering, at(9, 0), adaEmail)
	w.cal.event = &calendar.Event{ID: eventID, MeetURL: meetX}
	w.mailer.err = errBoom

	err := w.work(w.notice(id, mail.Confirmation, token, 1))
	if !errors.Is(err, errBoom) {
		t.Fatalf("work with the mail failing = %v; want errBoom, so River retries", err)
	}

	w.mailer.err = nil

	err = w.work(w.notice(id, mail.Confirmation, token, 2))
	if err != nil || len(w.cal.eventCalls()) != 1 ||
		w.mailer.all()[0].booking.MeetURL != meetX {
		t.Fatalf("retry = %v, asked %v; want one insert in all, the Meet link mailed", err, w.cal.eventCalls())
	}
}

func TestTheNoticeReportsWhatItCannotReadOrStore(t *testing.T) {
	w := newWorld(t)
	id, token := w.insert(w.offering, at(9, 0), adaEmail)
	w.cal.event = &calendar.Event{ID: eventID}

	w.b.db = failingQuery{DB: w.db, match: "UPDATE bookings"}

	err := w.work(w.notice(id, mail.Confirmation, token, 1))
	if !errors.Is(err, errBoom) {
		t.Errorf("work with the event update failing = %v; want errBoom", err)
	}

	w.b.hours = brokenHours(t)

	err = w.work(w.notice(id, mail.Confirmation, token, 1))
	if err == nil {
		t.Error("work with availability failing = nil error")
	}

	w.b.db = failingDB{}

	err = w.work(w.notice(id, mail.Confirmation, token, 1))
	if !errors.Is(err, errBoom) {
		t.Errorf("work with the database failing = %v; want errBoom", err)
	}
}

// The insert-then-confirm job end to end (.:V6): a booking POST commits
// with its job, a running River client on the notice queue picks it up,
// inserts the event and confirms.
func TestABookedSlotIsConfirmedByTheRunningNoticeQueue(t *testing.T) {
	w, pool := committed(t)
	w.cal.event = &calendar.Event{ID: eventID, MeetURL: meetFake}

	workers := river.NewWorkers()
	w.b.AddWorkers(workers)

	jobs, err := river.NewClient(riverpgxv5.New(pool), &river.Config{
		Queues: map[string]river.QueueConfig{NoticeQueue: {MaxWorkers: 1}}, Workers: workers,
		FetchCooldown: 20 * time.Millisecond, FetchPollInterval: 50 * time.Millisecond,
	})
	if err != nil {
		t.Fatal(err)
	}

	err = jobs.Start(t.Context())
	if err != nil {
		t.Fatal(err)
	}

	t.Cleanup(func() { _ = jobs.Stop(context.Background()) })

	resp := serve(t, w.b, pool, jobs).post("/intro-30/bookings", bookForm(at(9, 0), adaEmail))
	if resp.code != http.StatusSeeOther {
		t.Fatalf("POST = %d %s", resp.code, resp.body)
	}

	deadline := time.Now().Add(10 * time.Second)
	for len(w.mailer.all()) == 0 && time.Now().Before(deadline) {
		time.Sleep(20 * time.Millisecond)
	}

	sent := w.mailer.all()
	if len(sent) != 1 || sent[0].booking.MeetURL != meetFake ||
		sent[0].booking.URL != localBase+resp.loc || w.cal.eventCalls()[0] != "insert" {
		t.Fatalf("mailed %+v after %v; want the confirmation after the insert, Meet and token links", sent, w.cal.calls)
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
