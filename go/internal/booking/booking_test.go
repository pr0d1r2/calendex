package booking

import (
	"calendex/internal/availability"
	"calendex/internal/booking/queries"
	"calendex/internal/calendar"
	"calendex/internal/mail"
	"calendex/internal/testdb"
	"context"
	"errors"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/riverqueue/river"
	"github.com/riverqueue/river/rivertype"
)

// The literals the tests share (goconst).
const (
	warsawName = "Europe/Warsaw"
	utcName    = "UTC"
	adaName    = "Ada Lovelace"
	adaEmail   = "ada@example.com"
	introName  = "Intro call"
	localBase  = "http://localhost:3103"
	loginPath  = "/login"
	eventID    = "evt-1"
	meetX      = "https://meet.google.com/x"
	startField = "start_at"
	notesLabel = "Notes"
	shortName  = "Ada"
	mondayNine = "2026-12-07T08:00:00Z"
	notesKey   = "notes"
	topicKey   = "topic"
	topicLabel = "Topic"
	meetFake   = "https://meet.google.com/aaa-bbbb-ccc"
)

// The spec world's clock (Tuesday 1 December 2026, 11:00 in Warsaw) and
// the Monday of the week the tests book in: a fixed now keeps every page
// and every 410 deterministic. Warsaw is UTC+1 in December.
var (
	testNow = time.Date(2026, 12, 1, 10, 0, 0, 0, time.UTC) //nolint:gochecknoglobals // a fixed clock, read only.
	monday  = time.Date(2026, 12, 7, 0, 0, 0, 0, time.UTC)  //nolint:gochecknoglobals // a fixed date, read only.
)

// errBoom is the failure the fakes answer when told to fail.
var errBoom = errors.New("boom")

// errGoogle is a Google failure as the calendar node answers it.
var errGoogle = errors.Join(calendar.ErrGoogle, errors.New("google answered 500")) //nolint:err113 // a fake's message.

// warsaw is the owner's zone of the spec world.
func warsaw(t *testing.T) *time.Location {
	t.Helper()

	zone, err := time.LoadLocation(warsawName)
	if err != nil {
		t.Fatal(err)
	}

	return zone
}

// at is Monday 7 December 2026 at that Warsaw wall-clock time, as UTC.
func at(hour, minute int) time.Time {
	return time.Date(2026, 12, 7, hour-1, minute, 0, 0, time.UTC)
}

// txDB is a transaction on the package database, rolled back when the
// test ends. Tests touching the database run serially: two transactions
// holding overlapping bookings would wait on each other's exclusion check.
//
//nolint:ireturn // pgx.Tx is pgx's own transaction type, an interface.
func txDB(t *testing.T) pgx.Tx {
	t.Helper()

	pool, _ := testdb.Pool(t)

	tx, err := pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}

	t.Cleanup(func() { _ = tx.Rollback(context.Background()) })

	return tx
}

// fakeCalendar is the calendar node as booking sees it: busy answers
// busy or err after running onBusy, if set; the event calls record
// themselves and answer event or eventErr.
type fakeCalendar struct {
	mu       sync.Mutex
	onBusy   func()
	busy     []calendar.Interval
	err      error
	event    *calendar.Event
	eventErr error
	calls    []string
	invites  []calendar.Invite
}

func (f *fakeCalendar) Busy(context.Context, time.Time, time.Time) ([]calendar.Interval, error) {
	f.record("busy")

	if f.onBusy != nil {
		f.onBusy()
	}

	return f.busy, f.err
}

func (f *fakeCalendar) InsertEvent(_ context.Context, invite calendar.Invite) (*calendar.Event, error) {
	f.record("insert")
	f.invites = append(f.invites, invite)

	return f.event, f.eventErr
}

func (f *fakeCalendar) UpdateEvent(_ context.Context, id string, invite calendar.Invite) (*calendar.Event, error) {
	f.record("update " + id)
	f.invites = append(f.invites, invite)

	return f.event, f.eventErr
}

func (f *fakeCalendar) DeleteEvent(_ context.Context, id string) error {
	f.record("delete " + id)

	return f.eventErr
}

func (f *fakeCalendar) record(call string) {
	f.mu.Lock()
	defer f.mu.Unlock()

	f.calls = append(f.calls, call)
}

// eventCalls are the calls other than busy.
func (f *fakeCalendar) eventCalls() []string {
	f.mu.Lock()
	defer f.mu.Unlock()

	return slices.DeleteFunc(slices.Clone(f.calls), func(call string) bool { return call == "busy" })
}

// sent is one DeliverBooking call.
type sent struct {
	kind    mail.Kind
	booking mail.Booking
}

// fakeMailer records every booking mail; err fails them.
type fakeMailer struct {
	mu   sync.Mutex
	sent []sent
	err  error
}

func (f *fakeMailer) DeliverBooking(_ context.Context, kind mail.Kind, booking mail.Booking) error {
	f.mu.Lock()
	defer f.mu.Unlock()

	if f.err != nil {
		return f.err
	}

	f.sent = append(f.sent, sent{kind: kind, booking: booking})

	return nil
}

func (f *fakeMailer) all() []sent {
	f.mu.Lock()
	defer f.mu.Unlock()

	return slices.Clone(f.sent)
}

// fakeJobs records the jobs a change enqueues; err fails the insert.
type fakeJobs struct {
	mu   sync.Mutex
	args []NoticeArgs
	err  error
}

func (f *fakeJobs) InsertTx(
	_ context.Context, _ pgx.Tx, args river.JobArgs, _ *river.InsertOpts,
) (*rivertype.JobInsertResult, error) {
	f.mu.Lock()
	defer f.mu.Unlock()

	if f.err != nil {
		return nil, f.err
	}

	notice, _ := args.(NoticeArgs)
	f.args = append(f.args, notice)

	return &rivertype.JobInsertResult{}, nil
}

func (f *fakeJobs) all() []NoticeArgs {
	f.mu.Lock()
	defer f.mu.Unlock()

	return slices.Clone(f.args)
}

// world is the spec world: event type intro-30 (30 minutes, no buffers)
// and Monday to Friday 09:00-17:00 in Warsaw, over one database, with
// fakes for calendar, mail and jobs, and the clock at testNow.
type world struct {
	t        *testing.T
	db       DB
	hours    *availability.Availability
	cal      *fakeCalendar
	mailer   *fakeMailer
	jobs     *fakeJobs
	b        *Booking
	offering availability.Offering
}

// newWorld is the spec world in a rolled-back transaction.
func newWorld(t *testing.T) *world {
	t.Helper()

	return worldOn(t, txDB(t))
}

// worldOn is the spec world over db.
func worldOn(t *testing.T, db DB) *world {
	t.Helper()

	hours, err := availability.New(availability.Config{TimeZone: warsawName}, db)
	if err != nil {
		t.Fatal(err)
	}

	w := &world{t: t, db: db, hours: hours, cal: &fakeCalendar{}, mailer: &fakeMailer{}, jobs: &fakeJobs{}}
	w.b = New(Config{BaseURL: localBase, SecretKey: "booking-test"}, db, Deps{
		Hours: hours, Calendar: w.cal, Mailer: w.mailer,
	})
	w.b.now = func() time.Time { return testNow }

	w.exec(`DELETE FROM availability_rules`)

	for weekday := 1; weekday <= 5; weekday++ {
		w.exec(`INSERT INTO availability_rules (weekday, start_time, end_time, created_at, updated_at)
			VALUES ($1, '09:00', '17:00', now(), now())`, weekday)
	}

	w.offering = w.eventType("intro-30", introName, 0, 0, `[]`)

	return w
}

// exec runs a statement or fails the test.
func (w *world) exec(sql string, args ...any) {
	w.t.Helper()

	_, err := w.db.Exec(w.t.Context(), sql, args...)
	if err != nil {
		w.t.Fatal(sql, err)
	}
}

// eventType adds an active 30-minute event type and answers its offering.
func (w *world) eventType(slug, name string, before, after int, questions string) availability.Offering {
	w.t.Helper()

	w.exec(`INSERT INTO event_types (slug, name, duration_min, buffer_before_min, buffer_after_min, questions,
		created_at, updated_at) VALUES ($1, $2, 30, $3, $4, $5::jsonb, now(), now())`,
		slug, name, before, after, questions)

	offering, ok, err := w.hours.EventType(w.t.Context(), slug)
	if err != nil || !ok {
		w.t.Fatal("event type", slug, ok, err)
	}

	return offering
}

// insert books the offering at start in Warsaw directly, as a POST
// would: its id and raw token.
func (w *world) insert(offering availability.Offering, start time.Time, email string) (int64, string) {
	w.t.Helper()

	token := newToken()

	id, err := queries.New(w.db).InsertBooking(w.t.Context(), queries.InsertBookingParams{
		EventTypeID: offering.ID, StartAt: start, EndAt: start.Add(time.Duration(offering.DurationMin) * time.Minute),
		BufferBeforeMin: int32(offering.BufferBeforeMin), //nolint:gosec // test minutes.
		BufferAfterMin:  int32(offering.BufferAfterMin),  //nolint:gosec // test minutes.
		Name:            adaName, Email: email, Answers: []byte(`{}`), Tz: warsawName,
		TokenSha256: digest(token), Now: testNow,
	})
	if err != nil {
		w.t.Fatal(err)
	}

	return id, token
}

// record is the stored booking with that id.
func (w *world) record(id int64) record {
	w.t.Helper()

	rec, ok, err := w.b.byID(w.t.Context(), id)
	if err != nil || !ok {
		w.t.Fatal("booking", id, ok, err)
	}

	return rec
}

// count is the number of bookings stored.
func (w *world) count() int {
	w.t.Helper()

	var n int

	err := w.db.QueryRow(w.t.Context(), `SELECT count(*) FROM bookings`).Scan(&n)
	if err != nil {
		w.t.Fatal(err)
	}

	return n
}

func TestNewTakesTheConfigAndTheDeps(t *testing.T) {
	t.Parallel()

	cal, mailer := &fakeCalendar{}, &fakeMailer{}
	b := New(Config{BaseURL: "http://localhost:9", SecretKey: "k"}, nil, Deps{Calendar: cal, Mailer: mailer})

	if b.baseURL != "http://localhost:9" || b.calendar != cal || b.mailer != mailer || b.now == nil {
		t.Fatalf("New = %+v; want the config, the deps and a clock", b)
	}

	if token, ok := b.sealer.unseal(b.sealer.seal("raw")); !ok || token != "raw" {
		t.Fatalf("New's sealer opens to %q, %v; want raw", token, ok)
	}
}

func TestFindAnswersTheSummary(t *testing.T) {
	w := newWorld(t)
	id, _ := w.insert(w.offering, at(9, 0), adaEmail)

	w.exec(`UPDATE bookings SET sequence = 3 WHERE id = $1`, id)

	got, ok, err := w.b.Find(t.Context(), id)

	want := Summary{
		ID: id, EventTypeID: w.offering.ID, StartAt: at(9, 0), EndAt: at(9, 30),
		Name: adaName, Email: adaEmail, TZ: warsawName, CreatedAt: testNow, Sequence: 3,
	}
	if err != nil || !ok || got != want || !got.Active() {
		t.Fatalf("Find = %+v, %v, %v; want %+v, active", got, ok, err, want)
	}
}

func TestFindAnswersFalseForNoBooking(t *testing.T) {
	w := newWorld(t)

	_, ok, err := w.b.Find(t.Context(), 1<<40)
	if ok || err != nil {
		t.Fatalf("Find(none) = %v, %v; want false, nil", ok, err)
	}
}

func TestFindReportsADatabaseError(t *testing.T) {
	t.Parallel()

	b := New(Config{}, failingDB{}, Deps{})

	_, _, err := b.Find(t.Context(), 1)
	if !errors.Is(err, errBoom) {
		t.Fatalf("Find on a failing database = %v; want errBoom", err)
	}
}

func TestASummaryIsNotActiveOnceCancelled(t *testing.T) {
	t.Parallel()

	if (Summary{CancelledAt: &testNow}).Active() {
		t.Fatal("a cancelled Summary is Active")
	}
}

func TestMailAnswersTheMailValueWithoutTheTokenLink(t *testing.T) {
	w := newWorld(t)
	id, _ := w.insert(w.offering, at(9, 0), adaEmail)

	got, ok, err := w.b.Mail(t.Context(), id)

	want := mail.Booking{
		ID: id, Title: introName, StartAt: at(9, 0), EndAt: at(9, 30), Name: adaName,
		Email: adaEmail, TimeZone: warsawName,
	}
	if err != nil || !ok || got != want {
		t.Fatalf("Mail = %+v, %v, %v; want %+v", got, ok, err, want)
	}
}

func TestMailAnswersFalseForNoBooking(t *testing.T) {
	w := newWorld(t)

	_, ok, err := w.b.Mail(t.Context(), 1<<40)
	if ok || err != nil {
		t.Fatalf("Mail(none) = %v, %v; want false, nil", ok, err)
	}
}

func TestMailReportsAnEventTypeItCannotRead(t *testing.T) {
	w := newWorld(t)
	id, _ := w.insert(w.offering, at(9, 0), adaEmail)
	w.b.hours = brokenHours(t)

	_, ok, err := w.b.Mail(t.Context(), id)
	if ok || err == nil {
		t.Fatalf("Mail with availability failing = %v, %v; want an error", ok, err)
	}
}

func TestUpcomingListsActiveBookingsStartingInTheRangeByStart(t *testing.T) {
	w := newWorld(t)
	later, _ := w.insert(w.offering, at(11, 0), "b@example.com")
	first, _ := w.insert(w.offering, at(9, 0), "a@example.com")
	gone, _ := w.insert(w.offering, at(10, 0), "c@example.com")
	w.insert(w.offering, at(12, 0), "d@example.com") // starts at the range's end: out.
	w.exec(`UPDATE bookings SET cancelled_at = now() WHERE id = $1`, gone)

	got, err := w.b.Upcoming(t.Context(), at(9, 0), at(12, 0))
	if err != nil || len(got) != 2 || got[0].ID != first || got[1].ID != later {
		t.Fatalf("Upcoming = %+v, %v; want %d then %d", got, err, first, later)
	}
}

func TestUpcomingReportsADatabaseError(t *testing.T) {
	t.Parallel()

	b := New(Config{}, failingDB{}, Deps{})

	_, err := b.Upcoming(t.Context(), testNow, testNow)
	if !errors.Is(err, errBoom) {
		t.Fatalf("Upcoming on a failing database = %v; want errBoom", err)
	}
}

func TestFollowTellsEveryListenerInTheTransactionAndJoinsTheirErrors(t *testing.T) {
	t.Parallel()

	b := New(Config{}, nil, Deps{})
	tx := failingCommit{}

	var heard []Event

	b.Follow(func(_ context.Context, in pgx.Tx, e Event) error {
		if in == tx {
			heard = append(heard, e)
		}

		return nil
	})
	b.Follow(func(context.Context, pgx.Tx, Event) error { return errBoom })

	event := Event{Name: Booked, ID: 7, StartAt: testNow, Sequence: 2}

	err := b.announce(t.Context(), tx, event)
	if !errors.Is(err, errBoom) || len(heard) != 1 || heard[0] != event {
		t.Fatalf("announce = %v, heard %+v; want errBoom and one booked.booking for 7 in tx", err, heard)
	}
}

func TestTheEventNamesAreRails(t *testing.T) {
	t.Parallel()

	if Booked != "booked.booking" || Rescheduled != "rescheduled.booking" || Cancelled != "cancelled.booking" {
		t.Fatal("event names differ from rails Booking::EVENTS")
	}
}

func TestByTokenFindsTheBookingByItsRawToken(t *testing.T) {
	w := newWorld(t)
	id, token := w.insert(w.offering, at(9, 0), adaEmail)

	rec, ok, err := w.b.byToken(t.Context(), token)
	if err != nil || !ok || rec.ID != id || rec.cancelled() {
		t.Fatalf("byToken = %+v, %v, %v; want booking %d, active", rec, ok, err, id)
	}

	if _, ok, _ := w.b.byToken(t.Context(), digest(token)); ok {
		t.Fatal("byToken found the booking by its digest; want the raw token only (.:V9)")
	}
}

func TestARecordStartedFromItsStartOn(t *testing.T) {
	t.Parallel()

	rec := record{StartAt: testNow}
	if rec.started(testNow.Add(-time.Second)) || !rec.started(testNow) || !rec.started(testNow.Add(time.Second)) {
		t.Fatal("started is not start <= now (booking:V4)")
	}
}

// failingDB fails every call with errBoom.
type failingDB struct{}

func (failingDB) Exec(context.Context, string, ...any) (pgconn.CommandTag, error) {
	return pgconn.CommandTag{}, errBoom
}

//nolint:ireturn // pgx.Rows is pgx's own type, an interface.
func (failingDB) Query(context.Context, string, ...any) (pgx.Rows, error) { return nil, errBoom }

//nolint:ireturn // pgx.Row is pgx's own type, an interface.
func (failingDB) QueryRow(context.Context, string, ...any) pgx.Row { return failingRow{} }

//nolint:ireturn // pgx.Tx is pgx's own transaction type, an interface.
func (failingDB) Begin(context.Context) (pgx.Tx, error) { return nil, errBoom }

// commitFailing is a database whose transactions fail to commit.
type commitFailing struct{ DB }

//nolint:ireturn // pgx.Tx is pgx's own transaction type, an interface.
func (c commitFailing) Begin(ctx context.Context) (pgx.Tx, error) {
	tx, err := c.DB.Begin(ctx)

	return failingCommit{tx}, err //nolint:wrapcheck // a pass-through fake.
}

// failingExec is a database failing every statement sent with Exec,
// itself and in its transactions, whose SQL holds match ("" is any).
type failingExec struct {
	DB

	match string
}

//nolint:ireturn // pgx.Tx is pgx's own transaction type, an interface.
func (f failingExec) Begin(ctx context.Context) (pgx.Tx, error) {
	tx, err := f.DB.Begin(ctx)

	return execFailingTx{Tx: tx, match: f.match}, err //nolint:wrapcheck // a pass-through fake.
}

func (f failingExec) Exec(ctx context.Context, sql string, args ...any) (pgconn.CommandTag, error) {
	if strings.Contains(sql, f.match) {
		return pgconn.CommandTag{}, errBoom
	}

	return f.DB.Exec(ctx, sql, args...) //nolint:wrapcheck // a pass-through fake.
}

type execFailingTx struct {
	pgx.Tx

	match string
}

func (e execFailingTx) Exec(ctx context.Context, sql string, args ...any) (pgconn.CommandTag, error) {
	if strings.Contains(sql, e.match) {
		return pgconn.CommandTag{}, errBoom
	}

	return e.Tx.Exec(ctx, sql, args...) //nolint:wrapcheck // a pass-through fake.
}

// failingQuery is a database failing every row query, itself and in its
// transactions, whose SQL holds match.
type failingQuery struct {
	DB

	match string
}

//nolint:ireturn // pgx.Tx is pgx's own transaction type, an interface.
func (f failingQuery) Begin(ctx context.Context) (pgx.Tx, error) {
	tx, err := f.DB.Begin(ctx)

	return queryFailingTx{Tx: tx, match: f.match}, err //nolint:wrapcheck // a pass-through fake.
}

//nolint:ireturn // pgx.Row is pgx's own type, an interface.
func (f failingQuery) QueryRow(ctx context.Context, sql string, args ...any) pgx.Row {
	if strings.Contains(sql, f.match) {
		return failingRow{}
	}

	return f.DB.QueryRow(ctx, sql, args...)
}

type queryFailingTx struct {
	pgx.Tx

	match string
}

//nolint:ireturn // pgx.Row is pgx's own type, an interface.
func (q queryFailingTx) QueryRow(ctx context.Context, sql string, args ...any) pgx.Row {
	if strings.Contains(sql, q.match) {
		return failingRow{}
	}

	return q.Tx.QueryRow(ctx, sql, args...)
}

type failingCommit struct{ pgx.Tx }

func (failingCommit) Commit(context.Context) error { return errBoom }

type failingRow struct{}

func (failingRow) Scan(...any) error { return errBoom }

// brokenHours is an availability node over a failing database.
func brokenHours(t *testing.T) *availability.Availability {
	t.Helper()

	hours, err := availability.New(availability.Config{TimeZone: warsawName}, failingDB{})
	if err != nil {
		t.Fatal(err)
	}

	return hours
}

// listen records every change w's node announces, each inside the
// transaction that makes it: the change reads back through that tx.
func (w *world) listen() *[]Event {
	var heard []Event

	w.b.Follow(func(ctx context.Context, tx pgx.Tx, e Event) error {
		rec, _, _ := found(queries.New(tx).BookingByID(ctx, e.ID))
		if rec.Sequence == int32(e.Sequence) && rec.StartAt.Equal(e.StartAt) { //nolint:gosec // test sequences.
			heard = append(heard, e)
		}

		return nil
	})

	return &heard
}

// queuedOne fails the test unless one notice of kind for id was queued,
// the token sealed in it (.:V9).
func (w *world) queuedOne(kind mail.Kind, id int64, token string) {
	w.t.Helper()

	jobs := w.jobs.all()
	if len(jobs) != 1 {
		w.t.Fatalf("queued %+v; want one %s notice", jobs, kind)
	}

	opened, _ := w.b.sealer.unseal(jobs[0].Sealed)
	if jobs[0].ID != id || jobs[0].Notice != kind || opened != token {
		w.t.Fatalf("queued %+v; want the %s notice of %d, the token sealed", jobs, kind, id)
	}
}
