package booking

import (
	"calendex/internal/availability"
	"calendex/internal/booking/queries"
	"context"
	"net/http"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
)

// rowID is the admin list's row id of a booking.
func rowID(id int64) string { return `<tr id="booking-` + strconv.FormatInt(id, 10) + `">` }

func TestTheAdminListSendsAVisitorWithoutTheSessionToLogin(t *testing.T) {
	w := newWorld(t)

	if resp := newBrowser(t, w).get("/admin"); resp.code != http.StatusSeeOther || resp.loc != loginPath {
		t.Fatalf("GET /admin = %d → %q; want 303 /login (.:V11)", resp.code, resp.loc)
	}
}

func TestTheAdminListShowsTheBookingsFromTodayOnByStart(t *testing.T) {
	w := newWorld(t)
	later, _ := w.insert(w.offering, at(11, 0), "later@example.com")
	first, _ := w.insert(w.offering, at(9, 0), adaEmail)
	today, _ := w.insert(w.offering, testNow.Add(-2*time.Hour), "today@example.com")
	ended, _ := w.insert(w.offering, testNow.Add(-26*time.Hour), "ended@example.com")
	b := newBrowser(t, w)
	b.signIn(w.db)

	resp := b.get("/admin")
	if resp.code != http.StatusOK || !resp.has(`<nav id="admin-nav"`, `id="logout-form"`, `<table id="bookings">`,
		"<th>When (Europe/Warsaw)</th>", rowID(today), rowID(first), rowID(later),
		"<td>Monday 7 December 2026, 09:00-09:30</td><td>Intro call</td>",
		`<td>Ada Lovelace &lt;<a href="mailto:ada@example.com">ada@example.com</a>&gt;</td>`) ||
		resp.has(rowID(ended), "no-bookings") {
		t.Fatalf("GET /admin = %d %s", resp.code, resp.body)
	}

	order := []int{
		strings.Index(resp.body, rowID(today)), strings.Index(resp.body, rowID(first)),
		strings.Index(resp.body, rowID(later)),
	}
	if order[0] > order[1] || order[1] > order[2] {
		t.Fatalf("rows at %v; want by start", order)
	}
}

func TestTheAdminListMarksCancelledBookingsAndNamesAGoneEventType(t *testing.T) {
	w := newWorld(t)
	cancelled, _ := w.insert(w.offering, at(9, 0), "a@example.com")
	w.insert(w.offering, at(10, 0), "b@example.com")
	w.exec(`UPDATE bookings SET cancelled_at = now() WHERE id = $1`, cancelled)
	w.exec(`DELETE FROM event_types`)
	b := newBrowser(t, w)
	b.signIn(w.db)

	resp := b.get("/admin")
	if !resp.has(rowID(cancelled), "Cancelled", "Booked", "<td>Meeting</td>") {
		t.Fatalf("GET /admin = %s; want Cancelled, Booked and the fallback title", resp.body)
	}
}

func TestTheAdminListSaysWhenThereAreNone(t *testing.T) {
	w := newWorld(t)
	b := newBrowser(t, w)
	b.signIn(w.db)

	if resp := b.get("/admin"); !resp.has(`<p id="no-bookings">No bookings from today on.</p>`) || resp.has(`<table`) {
		t.Fatalf("GET /admin = %s; want #no-bookings", resp.body)
	}
}

func TestTheAdminListAsksEachEventTypeOnce(t *testing.T) {
	w := newWorld(t)
	for hour := 9; hour < 13; hour++ {
		w.insert(w.offering, at(hour, 0), "a@example.com")
	}

	rows, err := queries.New(w.db).AdminBookings(t.Context(), testNow)
	if err != nil {
		t.Fatal(err)
	}

	counted := &countingDB{DB: w.db}

	hours, err := availability.New(availability.Config{TimeZone: warsawName}, counted)
	if err != nil {
		t.Fatal(err)
	}

	w.b.hours = hours

	list, err := (&site{Booking: w.b}).listed(t.Context(), rows)
	if err != nil || len(list) != 4 || counted.rows != 1 {
		t.Fatalf("listed = %d rows, %v, %d queries; want one event type query", len(list), err, counted.rows)
	}
}

// countingDB counts the single-row queries sent through it.
type countingDB struct {
	DB

	rows int
}

//nolint:ireturn // pgx.Row is pgx's own row type, an interface.
func (c *countingDB) QueryRow(ctx context.Context, sql string, args ...any) pgx.Row {
	c.rows++

	return c.DB.QueryRow(ctx, sql, args...)
}

func TestTheAdminListAnswers500WhenItCannotRead(t *testing.T) {
	w := newWorld(t)
	w.insert(w.offering, at(9, 0), "a@example.com")
	b := newBrowser(t, w)
	b.signIn(w.db)

	w.b.hours = brokenHours(t)
	if resp := b.get("/admin"); resp.code != http.StatusInternalServerError {
		t.Errorf("GET /admin with availability failing = %d; want 500", resp.code)
	}

	w.b.db = failingDB{}
	if resp := b.get("/admin"); resp.code != http.StatusInternalServerError {
		t.Errorf("GET /admin with the database failing = %d; want 500", resp.code)
	}
}
