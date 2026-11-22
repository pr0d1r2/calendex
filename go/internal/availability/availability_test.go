package availability

import (
	"calendex/internal/availability/queries"
	"calendex/internal/testdb"
	"context"
	"errors"
	"reflect"
	"slices"
	"sync/atomic"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

var errBroken = errors.New("database is down")

// Test words goconst wants named.
const (
	at0900        = "09:00"
	at1000        = "10:00"
	at1100        = "11:00"
	at1200        = "12:00"
	at1300        = "13:00"
	christmasEve  = "2026-12-24"
	deleteMethod  = "delete"
	durationField = "duration_min"
	nameField     = "name"
	introCall     = "Intro call"
	intro         = "Intro"
	auckland      = "Pacific/Auckland"
	slugInvalid   = "Slug is invalid"
	slugField     = "slug"
	errorsID      = `id="errors"`
)

// txDB is a transaction on the package database, rolled back when the
// test ends, so parallel tests never see each other's rows; counter
// sees every query sent on it (the query budget, go C4).
//
//nolint:ireturn // pgx.Tx is pgx's own transaction type, an interface.
func txDB(t *testing.T) (pgx.Tx, *testdb.Counter) {
	t.Helper()

	pool, counter := testdb.Pool(t)

	tx, err := pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}

	t.Cleanup(func() { _ = tx.Rollback(context.Background()) })

	return tx, counter
}

// newNode is the node in Europe/Warsaw over db, its clock frozen at now.
func newNode(t *testing.T, db queries.DBTX, now time.Time) *Availability {
	t.Helper()

	a, err := New(Config{TimeZone: warsaw}, db)
	if err != nil {
		t.Fatal(err)
	}

	a.now = func() time.Time { return now }

	return a
}

// eventType inserts an active 30-minute event type, change applied first.
func eventType(
	t *testing.T, db queries.DBTX, slug, name string, change ...func(*queries.CreateEventTypeParams),
) int64 {
	t.Helper()

	row := queries.CreateEventTypeParams{
		Slug: slug, Name: name, DurationMin: 30, HorizonDays: 60, Questions: []byte("[]"), Active: true,
	}
	for _, apply := range change {
		apply(&row)
	}

	id, err := queries.New(db).CreateEventType(t.Context(), row)
	if err != nil {
		t.Fatal(err)
	}

	return id
}

func inactive(row *queries.CreateEventTypeParams) { row.Active = false }

func rule(t *testing.T, db queries.DBTX, weekday int32, start, end string) int64 {
	t.Helper()

	id, err := queries.New(db).CreateRule(t.Context(), queries.CreateRuleParams{
		Weekday: weekday, StartTime: start, EndTime: end,
	})
	if err != nil {
		t.Fatal(err)
	}

	return id
}

func dateOverride(t *testing.T, db queries.DBTX, date string, kind Kind) int64 {
	t.Helper()

	day, _ := time.Parse(time.DateOnly, date)

	id, err := queries.New(db).CreateOverride(t.Context(), queries.CreateOverrideParams{
		Date: day, StartTime: at1000, EndTime: at1100, Kind: string(kind),
	})
	if err != nil {
		t.Fatal(err)
	}

	return id
}

// flakyDB passes queries to db and fails from the failAt-th one on.
type flakyDB struct {
	db     queries.DBTX
	failAt int64
	calls  atomic.Int64
}

func (f *flakyDB) Exec(ctx context.Context, sql string, args ...any) (pgconn.CommandTag, error) {
	if f.fail() {
		return pgconn.CommandTag{}, errBroken
	}

	return f.db.Exec(ctx, sql, args...) //nolint:wrapcheck // a stand-in, said as is.
}

//nolint:ireturn // pgx.Rows is pgx's own interface.
func (f *flakyDB) Query(ctx context.Context, sql string, args ...any) (pgx.Rows, error) {
	if f.fail() {
		return nil, errBroken
	}

	return f.db.Query(ctx, sql, args...) //nolint:wrapcheck // a stand-in, said as is.
}

//nolint:ireturn // pgx.Row is pgx's own interface.
func (f *flakyDB) QueryRow(ctx context.Context, sql string, args ...any) pgx.Row {
	if f.fail() {
		return brokenRow{}
	}

	return f.db.QueryRow(ctx, sql, args...)
}

func (f *flakyDB) fail() bool { return f.calls.Add(1) >= f.failAt }

type brokenRow struct{}

func (brokenRow) Scan(...any) error { return errBroken }

// 23:30 UTC on 30 Nov 2026 is already 1 Dec in Warsaw.
func lateNovember() time.Time { return time.Date(2026, 11, 30, 23, 30, 0, 0, time.UTC) }

func TestNewRefusesAnUnknownZone(t *testing.T) {
	t.Parallel()

	a, err := New(Config{TimeZone: "Mars/Olympus"}, nil)
	if a != nil || err == nil {
		t.Fatalf("New(Mars/Olympus) = %v, %v; want an error", a, err)
	}
}

func TestNewTakesTheZoneAndTheWallClock(t *testing.T) {
	t.Parallel()

	a, err := New(Config{TimeZone: auckland}, nil)
	if err != nil || a.TimeZone().String() != auckland {
		t.Fatalf("New() = %v, %v; want Pacific/Auckland", a, err)
	}

	if since := time.Since(a.now()); since < 0 || since > time.Minute {
		t.Fatalf("New().now() is %v from the wall clock; want time.Now", since)
	}
}

func TestEventTypesListsTheActiveOnesByName(t *testing.T) {
	t.Parallel()

	db, _ := txDB(t)
	eventType(t, db, "api-zoom", "Zoom chat")
	eventType(t, db, "api-intro", intro)
	eventType(t, db, "api-hidden", "Hidden", inactive)

	got, err := newNode(t, db, lateNovember()).EventTypes(t.Context())
	if err != nil {
		t.Fatal(err)
	}

	slugs := make([]string, 0, len(got))
	for _, offering := range got {
		slugs = append(slugs, offering.Slug)
	}

	if !slices.Equal(slugs, []string{"api-intro", "api-zoom"}) {
		t.Fatalf("EventTypes() = %v; want api-intro, api-zoom", slugs)
	}
}

func TestEventTypeHandsOutTheBookerSideValue(t *testing.T) {
	t.Parallel()

	db, _ := txDB(t)
	id := eventType(t, db, "api-value", introCall, func(row *queries.CreateEventTypeParams) {
		row.BufferBeforeMin, row.BufferAfterMin, row.MinNoticeMin, row.HorizonDays = 5, 10, 120, 21
		row.Questions = encodeQuestions(parseQuestions("Topic *"))
	})

	got, ok, err := newNode(t, db, lateNovember()).EventType(t.Context(), "api-value")
	want := Offering{
		ID: id, Slug: "api-value", Name: introCall, DurationMin: 30,
		BufferBeforeMin: 5, BufferAfterMin: 10, MinNoticeMin: 120, HorizonDays: 21,
		Questions: []Question{{Key: "topic", Label: "Topic", Required: true}},
	}

	if err != nil || !ok || !reflect.DeepEqual(got, want) {
		t.Fatalf("EventType() = %+v, %v, %v; want %+v", got, ok, err, want)
	}
}

func TestEventTypeIsNotFoundWhenInactiveOrUnknown(t *testing.T) {
	t.Parallel()

	db, _ := txDB(t)
	eventType(t, db, "api-off", "Off", inactive)
	a := newNode(t, db, lateNovember())

	for _, slug := range []string{"api-off", "api-none", ""} {
		_, ok, err := a.EventType(t.Context(), slug)
		if ok || err != nil {
			t.Errorf("EventType(%q) = %v, %v; want not found", slug, ok, err)
		}
	}
}

func TestEventTypeByIDFindsAnInactiveOne(t *testing.T) {
	t.Parallel()

	db, _ := txDB(t)
	id := eventType(t, db, "api-byid", "Off", inactive)
	a := newNode(t, db, lateNovember())

	got, ok, err := a.EventTypeByID(t.Context(), id)
	if !ok || err != nil || got.ID != id {
		t.Fatalf("EventTypeByID(%d) = %+v, %v, %v; want it", id, got, ok, err)
	}

	_, ok, err = a.EventTypeByID(t.Context(), 0)
	if ok || err != nil {
		t.Fatalf("EventTypeByID(0) = %v, %v; want not found", ok, err)
	}
}

func TestEventTypeLookupsReportADatabaseError(t *testing.T) {
	t.Parallel()

	a := newNode(t, &flakyDB{failAt: 1}, lateNovember())

	_, listErr := a.EventTypes(t.Context())
	_, _, slugErr := a.EventType(t.Context(), "x")
	_, _, idErr := a.EventTypeByID(t.Context(), 1)

	for _, err := range []error{listErr, slugErr, idErr} {
		if !errors.Is(err, errBroken) {
			t.Errorf("lookup error = %v; want the database's", err)
		}
	}
}

// availability §I rules(event_type), .:V3, .:V4.
func TestRulesHandsOutEveryWeeklyRangeByWeekdayThenStart(t *testing.T) {
	t.Parallel()

	db, _ := txDB(t)
	rule(t, db, 2, at0900, at1200)
	rule(t, db, 1, at1300, "17:00")
	rule(t, db, 1, "08:00", "12:30")

	got, err := newNode(t, db, lateNovember()).Rules(t.Context(), Offering{HorizonDays: 7})
	want := []Weekly{
		{Weekday: time.Monday, StartTime: "08:00", EndTime: "12:30"},
		{Weekday: time.Monday, StartTime: at1300, EndTime: "17:00"},
		{Weekday: time.Tuesday, StartTime: at0900, EndTime: at1200},
	}

	if err != nil || !slices.Equal(got.Weekly, want) || got.TimeZone.String() != warsaw {
		t.Fatalf("Rules() = %+v, %v; want %v in %s", got, err, want, warsaw)
	}
}

func TestRulesHandsOutTheOverridesFromTodayToTheHorizonInTheOwnerZone(t *testing.T) {
	t.Parallel()

	db, _ := txDB(t)
	for _, date := range []string{"2026-11-30", "2026-12-01", "2026-12-08", "2026-12-09"} {
		dateOverride(t, db, date, Remove)
	}

	got, err := newNode(t, db, lateNovember()).Rules(t.Context(), Offering{HorizonDays: 7})
	if err != nil {
		t.Fatal(err)
	}

	dates := make([]string, 0, len(got.Overrides))
	for _, override := range got.Overrides {
		dates = append(dates, override.Date.Format(time.DateOnly))
	}

	if !slices.Equal(dates, []string{"2026-12-01", "2026-12-08"}) {
		t.Fatalf("Rules().Overrides dates = %v; want 2026-12-01, 2026-12-08", dates)
	}
}

func TestRulesHandsOutBothKindsAsValues(t *testing.T) {
	t.Parallel()

	db, _ := txDB(t)
	dateOverride(t, db, "2026-12-02", Add)

	got, err := newNode(t, db, lateNovember()).Rules(t.Context(), Offering{HorizonDays: 7})
	want := Override{Date: time.Date(2026, 12, 2, 0, 0, 0, 0, time.UTC), StartTime: at1000, EndTime: at1100, Kind: Add}

	if err != nil || len(got.Overrides) != 1 || got.Overrides[0] != want {
		t.Fatalf("Rules().Overrides = %+v, %v; want %+v", got.Overrides, err, want)
	}
}

func TestRulesTakesTwoQueries(t *testing.T) {
	t.Parallel()

	db, counter := txDB(t)
	a := newNode(t, db, lateNovember())
	before := counter.Count()

	_, err := a.Rules(t.Context(), Offering{HorizonDays: 7})
	if spent := counter.Count() - before; err != nil || spent != 2 {
		t.Fatalf("Rules() sent %d queries, %v; want 2", spent, err)
	}
}

func TestRulesReportsADatabaseError(t *testing.T) {
	t.Parallel()

	db, _ := txDB(t)

	for failAt := int64(1); failAt <= 2; failAt++ {
		_, err := newNode(t, &flakyDB{db: db, failAt: failAt}, lateNovember()).Rules(t.Context(), Offering{})
		if !errors.Is(err, errBroken) {
			t.Errorf("Rules() with query %d failing = %v; want the database's error", failAt, err)
		}
	}
}
