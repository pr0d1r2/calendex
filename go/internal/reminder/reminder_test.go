package reminder

import (
	"calendex/internal/booking"
	"calendex/internal/mail"
	"calendex/internal/testdb"
	"context"
	"encoding/json"
	"errors"
	"sync"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riverqueue/river"
	"github.com/riverqueue/river/riverdriver/riverpgxv5"
	"github.com/riverqueue/river/rivertype"
)

// "Now" is Monday 30 November 2026, 08:00 UTC; the booking starts a week
// later (rails reminder spec).
var (
	testNow   = time.Date(2026, 11, 30, 8, 0, 0, 0, time.UTC) //nolint:gochecknoglobals // a fixed clock, read only.
	testStart = time.Date(2026, 12, 7, 9, 0, 0, 0, time.UTC)  //nolint:gochecknoglobals // as above.
)

const (
	bookerEmail = "booker@example.com"
	missingID   = int64(0)
)

// changeTx stands for the transaction of the booking change a listener
// is told of; the fakes only check it is the one handed on.
type changeTx struct{ pgx.Tx }

var (
	errBoom      = errors.New("boom")
	errOutsideTx = errors.New("queued outside the change's transaction")
)

// fakeBookings is the booking node as reminder reads it: one booking per
// id, moved and cancelled as booking does, or an error per call.
type fakeBookings struct {
	mu        sync.Mutex
	bookings  map[int64]*booked
	listeners []booking.Listener
	findErr   error
	mailer    *fakeMailer
}

// booked is one booking's state.
type booked struct {
	start     time.Time
	sequence  int
	cancelled bool
}

func (f *fakeBookings) Find(_ context.Context, id int64) (booking.Summary, bool, error) {
	f.mu.Lock()
	defer f.mu.Unlock()

	b, ok := f.bookings[id]
	if f.findErr != nil || !ok {
		return booking.Summary{}, false, f.findErr
	}

	summary := booking.Summary{
		ID: id, StartAt: b.start, EndAt: b.start.Add(30 * time.Minute), Email: bookerEmail, Sequence: b.sequence,
	}
	if b.cancelled {
		summary.CancelledAt = &testNow
	}

	return summary, true, nil
}

// Remind queues the reminder's copies as booking does; the fake mails
// them at once, as the booking at that moment, remembering the origin.
func (f *fakeBookings) Remind(_ context.Context, id, origin int64) error {
	f.mu.Lock()
	b := f.bookings[id]
	f.mu.Unlock()

	f.mailer.origins = append(f.mailer.origins, origin)

	return f.mailer.deliver(mail.Booking{ID: id, Email: bookerEmail, StartAt: b.start, Sequence: b.sequence})
}

func (f *fakeBookings) Follow(listener booking.Listener) {
	f.listeners = append(f.listeners, listener)
}

// announce tells every listener of a change in its transaction, with the
// booking's start and SEQUENCE, as booking does.
func (f *fakeBookings) announce(t *testing.T, name string) {
	t.Helper()

	b := f.bookings[bookingID]
	event := booking.Event{Name: name, ID: bookingID, StartAt: b.start, Sequence: b.sequence}

	for _, listener := range f.listeners {
		err := listener(t.Context(), changeTx{}, event)
		if err != nil {
			t.Fatal(name, err)
		}
	}
}

// move reschedules the booking as booking does: SEQUENCE + 1.
func (f *fakeBookings) move(start time.Time) {
	f.mu.Lock()
	defer f.mu.Unlock()

	f.bookings[bookingID].start = start
	f.bookings[bookingID].sequence++
}

// cancel cancels the booking as booking does.
func (f *fakeBookings) cancel() {
	f.mu.Lock()
	defer f.mu.Unlock()

	f.bookings[bookingID].cancelled = true
}

// fakeMailer records each reminder booking's Remind queues.
type fakeMailer struct {
	mu      sync.Mutex
	sent    []mail.Booking
	kinds   []mail.Kind
	origins []int64
	err     error
}

func (f *fakeMailer) deliver(b mail.Booking) error {
	f.mu.Lock()
	defer f.mu.Unlock()

	if f.err != nil {
		return f.err
	}

	f.kinds = append(f.kinds, mail.Reminder)
	f.sent = append(f.sent, b)

	return nil
}

// count is how many reminders went.
func (f *fakeMailer) count() int {
	f.mu.Lock()
	defer f.mu.Unlock()

	return len(f.sent)
}

// queued is one inserted job.
type queued struct {
	args Args
	at   time.Time
}

// fakeJobs records each insert made in the change's transaction, or
// answers err.
type fakeJobs struct {
	queued []queued
	err    error
}

func (f *fakeJobs) InsertTx(_ context.Context, tx pgx.Tx, args river.JobArgs, opts *river.InsertOpts) (
	*rivertype.JobInsertResult, error,
) {
	if f.err != nil {
		return nil, f.err
	}

	if tx != (changeTx{}) {
		return nil, errOutsideTx
	}

	reminder, _ := args.(Args)
	f.queued = append(f.queued, queued{args: reminder, at: opts.ScheduledAt})

	return &rivertype.JobInsertResult{}, nil
}

// world is one booking (id 1, at testStart, SEQUENCE 0) and the reminder
// node over it at testNow, following its events.
type world struct {
	t        *testing.T
	bookings *fakeBookings
	mailer   *fakeMailer
	jobs     *fakeJobs
	r        *Reminder
}

const (
	bookingID     = int64(1)
	reminderJobID = int64(42)
)

func newWorld(t *testing.T) *world {
	t.Helper()

	w := &world{t: t, mailer: &fakeMailer{}, jobs: &fakeJobs{}}
	w.bookings = &fakeBookings{bookings: map[int64]*booked{bookingID: {start: testStart}}, mailer: w.mailer}
	w.r = New(w.bookings)
	w.r.now = func() time.Time { return testNow }
	w.r.Follow(w.bookings, w.jobs)

	return w
}

// at moves the world's "now".
func (w *world) at(now time.Time) {
	w.r.now = func() time.Time { return now }
}

// schedule runs Schedule for the world's booking as booked, or fails
// the test.
func (w *world) schedule() {
	w.t.Helper()

	err := w.r.Schedule(w.t.Context(), changeTx{}, w.jobs, booking.Event{
		Name: booking.Booked, ID: bookingID, StartAt: testStart,
	})
	if err != nil {
		w.t.Fatal(err)
	}
}

// runDue runs every queued reminder once, as River does when both the
// old and the new times are past.
func (w *world) runDue() {
	w.t.Helper()

	for _, job := range w.jobs.queued {
		err := w.work(job.args)
		if err != nil {
			w.t.Fatal(err)
		}
	}
}

// work runs the reminder worker on those args.
func (w *world) work(args Args) error {
	job := &river.Job[Args]{JobRow: &rivertype.JobRow{ID: reminderJobID}, Args: args}

	return (&worker{reminder: w.r}).Work(w.t.Context(), job)
}

// wantQueued fails unless exactly the one job (args, at) was queued.
func (w *world) wantQueued(args Args, at time.Time) {
	w.t.Helper()

	if len(w.jobs.queued) != 1 || w.jobs.queued[0].args != args || !w.jobs.queued[0].at.Equal(at) {
		w.t.Fatalf("queued %+v; want one %+v at %v", w.jobs.queued, args, at)
	}
}

// wantNone fails if anything was queued.
func (w *world) wantNone() {
	w.t.Helper()

	if len(w.jobs.queued) != 0 {
		w.t.Fatalf("queued %+v; want nothing", w.jobs.queued)
	}
}

func TestTheLeadIsTwentyFourHours(t *testing.T) {
	t.Parallel()

	if Lead != 24*time.Hour {
		t.Fatalf("Lead = %v; want 24h (.:V8)", Lead)
	}
}

func TestScheduleQueuesTheReminderAtStartLessTwentyFourHours(t *testing.T) {
	t.Parallel()

	w := newWorld(t)
	w.schedule()
	w.wantQueued(Args{ID: bookingID}, testStart.Add(-24*time.Hour))
}

func TestScheduleQueuesOneForABookingMadeExactlyTwentyFourHoursAhead(t *testing.T) {
	t.Parallel()

	w := newWorld(t)
	w.at(testStart.Add(-24 * time.Hour))
	w.schedule()
	w.wantQueued(Args{ID: bookingID}, testStart.Add(-24*time.Hour))
}

func TestScheduleQueuesNothingForABookingMadeLessThanTwentyFourHoursAhead(t *testing.T) {
	t.Parallel()

	w := newWorld(t)
	w.at(testStart.Add(-23 * time.Hour))
	w.schedule()
	w.wantNone()
}

func TestScheduleReportsAFailedQueue(t *testing.T) {
	t.Parallel()

	w := newWorld(t)
	w.jobs.err = errBoom

	err := w.r.Schedule(t.Context(), changeTx{}, w.jobs, booking.Event{ID: bookingID, StartAt: testStart})
	if !errors.Is(err, errBoom) || err.Error() != "reminder: queue: boom" {
		t.Errorf("Schedule() = %v; want reminder: queue: boom", err)
	}
}

func TestFollowingSchedulesOnBooked(t *testing.T) {
	t.Parallel()

	w := newWorld(t)
	w.bookings.announce(t, booking.Booked)
	w.wantQueued(Args{ID: bookingID}, testStart.Add(-24*time.Hour))
}

func TestFollowingSchedulesAtTheNewStartOnRescheduled(t *testing.T) {
	t.Parallel()

	w := newWorld(t)
	w.bookings.move(testStart.Add(24 * time.Hour))
	w.bookings.announce(t, booking.Rescheduled)
	w.wantQueued(Args{ID: bookingID, Sequence: 1}, testStart)
}

func TestFollowingSchedulesNothingOnCancelled(t *testing.T) {
	t.Parallel()

	w := newWorld(t)
	w.bookings.cancel()
	w.bookings.announce(t, booking.Cancelled)
	w.wantNone()
}

func TestFollowingIgnoresAnEventItDoesNotKnow(t *testing.T) {
	t.Parallel()

	w := newWorld(t)
	w.bookings.announce(t, "noted.booking")
	w.wantNone()
}

func TestEndToEndMailsTheReminderOnce(t *testing.T) {
	t.Parallel()

	w := newWorld(t)
	w.bookings.announce(t, booking.Booked)
	w.runDue()

	if w.mailer.count() != 1 || w.mailer.kinds[0] != mail.Reminder || w.mailer.sent[0].Email != bookerEmail {
		t.Fatalf("sent %v %+v; want one reminder to booker and owner (.:V8)", w.mailer.kinds, w.mailer.sent)
	}
}

func TestEndToEndMailsOnceAfterARescheduleTheOldReminderVoid(t *testing.T) {
	t.Parallel()

	w := newWorld(t)
	w.bookings.announce(t, booking.Booked)
	w.bookings.move(testStart.Add(24 * time.Hour))
	w.bookings.announce(t, booking.Rescheduled)
	w.runDue()

	if w.mailer.count() != 1 || w.mailer.sent[0].Sequence != 1 {
		t.Fatalf("sent %+v; want only the moved booking's reminder (reminder:V2)", w.mailer.sent)
	}
}

func TestEndToEndMailsOnceAfterAMoveAwayAndBack(t *testing.T) {
	t.Parallel()

	w := newWorld(t)
	w.bookings.announce(t, booking.Booked)
	w.bookings.move(testStart.Add(24 * time.Hour))
	w.bookings.announce(t, booking.Rescheduled)
	w.bookings.move(testStart)
	w.bookings.announce(t, booking.Rescheduled)
	w.runDue()

	if w.mailer.count() != 1 || w.mailer.sent[0].Sequence != 2 {
		t.Fatalf("sent %+v; want one reminder, at SEQUENCE 2 (rails reminder README)", w.mailer.sent)
	}
}

func TestEndToEndMailsNothingAfterACancel(t *testing.T) {
	t.Parallel()

	w := newWorld(t)
	w.bookings.announce(t, booking.Booked)
	w.bookings.cancel()
	w.bookings.announce(t, booking.Cancelled)
	w.runDue()

	if w.mailer.count() != 0 {
		t.Fatalf("sent %+v; want nothing (reminder:V1)", w.mailer.sent)
	}
}

// .:V8: the reminder rides the change's transaction (a rolled-back
// change queues none) and is one per booking and SEQUENCE.
func TestScheduleQueuesOneRiverJobPerBookingAndSequenceInTheTransaction(t *testing.T) {
	t.Parallel()

	pool, _ := testdb.Pool(t)

	jobs, err := river.NewClient(riverpgxv5.New(pool), &river.Config{})
	if err != nil {
		t.Fatal(err)
	}

	// Far ahead, so no running worker takes it; the id is this test's own.
	start := time.Date(2040, 1, 7, 9, 0, 0, 0, time.UTC)
	id := int64(4040)
	w := newWorld(t)
	event := booking.Event{Name: booking.Rescheduled, ID: id, StartAt: start, Sequence: 3}

	inTx(t, pool, false, w.scheduling(jobs, event))
	inTx(t, pool, true, w.scheduling(jobs, event))
	inTx(t, pool, true, w.scheduling(jobs, event))

	var count int

	_ = pool.QueryRow(t.Context(), `SELECT count(*) FROM river_job WHERE kind = 'reminder'
		AND (args->>'id')::bigint = $1`, id).Scan(&count)
	if count != 1 {
		t.Fatalf("%d reminder jobs after a rolled-back change and two queued; want 1", count)
	}

	var (
		queue, kind string
		at          time.Time
		raw         []byte
	)

	err = pool.QueryRow(t.Context(), `DELETE FROM river_job WHERE kind = 'reminder' AND (args->>'id')::bigint = $1
		RETURNING queue, kind, scheduled_at, args`, id).Scan(&queue, &kind, &at, &raw)
	if err != nil {
		t.Fatal(err)
	}

	var args Args

	want := Args{ID: id, Sequence: 3}

	err = json.Unmarshal(raw, &args)
	if err != nil || queue != Queue || kind != Queue || !at.Equal(start.Add(-Lead)) || args != want {
		t.Fatalf("river_job %s %s at %v args %s (%v); want reminder at start - 24 h with id and SEQUENCE",
			queue, kind, at, raw, err)
	}
}

// scheduling is Schedule of event on jobs, for inTx; it fails the test
// on an error.
func (w *world) scheduling(jobs Jobs, event booking.Event) func(pgx.Tx) {
	return func(tx pgx.Tx) {
		err := w.r.Schedule(w.t.Context(), tx, jobs, event)
		if err != nil {
			w.t.Fatal(err)
		}
	}
}

// inTx runs fn in a transaction on pool, committed or rolled back.
func inTx(t *testing.T, pool *pgxpool.Pool, commit bool, fn func(pgx.Tx)) {
	t.Helper()

	tx, err := pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}

	defer func() { _ = tx.Rollback(context.Background()) }()

	fn(tx)

	if commit {
		err = tx.Commit(t.Context())
		if err != nil {
			t.Fatal(err)
		}
	}
}
