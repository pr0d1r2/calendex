package booking

import (
	"calendex/internal/booking/queries"
	"calendex/internal/mail"
	"context"
	"net/http"
	"net/url"
	"testing"
	"time"
)

// booked is the spec world with one booking at 09:00 Monday: its id,
// raw token and a browser.
func booked(t *testing.T) (*world, int64, string, *browser) {
	t.Helper()

	w := newWorld(t)
	id, token := w.insert(w.offering, at(9, 0), adaEmail)

	return w, id, token, newBrowser(t, w)
}

func TestTheConfirmationShowsTheBookingWithCancelAndReschedule(t *testing.T) {
	w, id, token, b := booked(t)
	w.exec(`UPDATE bookings SET meet_url = 'https://meet.google.com/aaa-bbbb-ccc' WHERE id = $1`, id)

	resp := b.get("/b/" + token)
	if resp.code != http.StatusOK || !resp.has(`<h1 id="booking-status" data-status="active">Booked: Intro call</h1>`,
		`<p id="booking-when">Monday 7 December 2026, 09:00-09:30 (Europe/Warsaw)</p>`,
		`<a id="meet-link" href="https://meet.google.com/aaa-bbbb-ccc">`,
		`<a id="reschedule-link" href="/b/`+token+`/reschedule">`, `action="/b/`+token+`/cancel" id="cancel-form"`) {
		t.Fatalf("GET /b/:token = %d %s", resp.code, resp.body)
	}
}

func TestTheConfirmationShowsTheTimeInTheBookerZone(t *testing.T) {
	w, id, token, b := booked(t)
	w.exec(`UPDATE bookings SET tz = 'UTC' WHERE id = $1`, id)

	if resp := b.get("/b/" + token); !resp.has("Monday 7 December 2026, 08:00-08:30 (UTC)") {
		t.Fatalf("GET /b/:token = %s; want UTC times", resp.body)
	}
}

func TestACancelledBookingShowsCancelledWithoutActions(t *testing.T) {
	w, id, token, b := booked(t)
	w.exec(`UPDATE bookings SET cancelled_at = now(), meet_url = 'https://meet.google.com/x' WHERE id = $1`, id)

	resp := b.get("/b/" + token)
	if resp.code != http.StatusOK || !resp.has(`data-status="cancelled">Cancelled: Intro call`) ||
		resp.has("cancel-form", "reschedule-link") || resp.has("meet-link") {
		t.Fatalf("GET /b/:token (cancelled) = %d %s", resp.code, resp.body)
	}
}

func TestTheConfirmationIs404ForAnUnknownTokenAnd410OnceStarted(t *testing.T) {
	w, _, token, b := booked(t)

	if resp := b.get("/b/not-a-real-token"); resp.code != http.StatusNotFound || !resp.has(`id="problem"`) {
		t.Errorf("GET /b/unknown = %d; want 404", resp.code)
	}

	w.b.now = func() time.Time { return at(9, 0) }
	for _, path := range []string{"/b/" + token, "/b/" + token + "/reschedule"} {
		if resp := b.get(path); resp.code != http.StatusGone || !resp.has(goneMessage) {
			t.Errorf("GET %s at its start = %d; want 410 (booking:V4)", path, resp.code)
		}
	}

	for _, path := range []string{"/b/" + token + "/cancel", "/b/" + token + "/reschedule"} {
		if resp := b.post(path, url.Values{startField: {at(10, 0).Format(time.RFC3339)}}); resp.code != http.StatusGone {
			t.Errorf("POST %s at its start = %d; want 410", path, resp.code)
		}
	}
}

func TestTheTokenPagesAnswer500WhenTheDatabaseFails(t *testing.T) {
	w, _, token, b := booked(t)
	b.get("/")
	w.b.db = failingDB{}

	if resp := b.get("/b/" + token); resp.code != http.StatusInternalServerError {
		t.Errorf("GET /b/:token = %d; want 500", resp.code)
	}
}

func TestTheConfirmationAnswers500WhenTheTitleFails(t *testing.T) {
	w, _, token, b := booked(t)
	w.b.hours = brokenHours(t)

	if resp := b.get("/b/" + token); resp.code != http.StatusInternalServerError {
		t.Errorf("GET /b/:token = %d; want 500", resp.code)
	}
}

func TestCancelCancelsQueuesTheNoticeAndAnswers303(t *testing.T) {
	w, id, token, b := booked(t)
	heard := w.listen()

	resp := b.post("/b/"+token+"/cancel", nil)
	if resp.code != http.StatusSeeOther || resp.loc != "/b/"+token {
		t.Fatalf("POST cancel = %d → %q; want 303 /b/:token", resp.code, resp.loc)
	}

	if rec := w.record(id); rec.CancelledAt == nil || !rec.CancelledAt.Equal(testNow) {
		t.Fatalf("cancelled_at = %v; want now", rec.CancelledAt)
	}

	w.queuedOne(mail.Cancel, id, token)

	if len(*heard) != 1 || (*heard)[0] != (Event{Name: Cancelled, ID: id, StartAt: at(9, 0)}) {
		t.Fatalf("heard %+v; want cancelled.booking", *heard)
	}
}

func TestASecondCancelChangesNothingAndQueuesNothing(t *testing.T) {
	w, id, token, b := booked(t)
	b.post("/b/"+token+"/cancel", nil)
	w.b.now = func() time.Time { return testNow.Add(time.Hour) }

	resp := b.post("/b/"+token+"/cancel", nil)
	if resp.code != http.StatusSeeOther || len(w.jobs.all()) != 1 || !w.record(id).CancelledAt.Equal(testNow) {
		t.Fatalf("second cancel = %d, %d queued; want 303, nothing more, the first time kept", resp.code, len(w.jobs.all()))
	}
}

func TestCancelAnswers500WhenItCannotStoreOrQueue(t *testing.T) {
	w, _, token, b := booked(t)
	b.get("/")

	w.jobs.err = errBoom

	if resp := b.post("/b/"+token+"/cancel", nil); resp.code != http.StatusInternalServerError {
		t.Errorf("POST cancel with the queue failing = %d; want 500", resp.code)
	}

	w.jobs.err = nil
	w.b.db = commitFailing{w.db}

	if resp := b.post("/b/"+token+"/cancel", nil); resp.code != http.StatusInternalServerError {
		t.Errorf("POST cancel whose commit fails = %d; want 500", resp.code)
	}
}

func TestCancelReportsAStatementFailure(t *testing.T) {
	w, _, token, b := booked(t)
	b.get("/")
	w.b.db = failingExec{DB: w.db}

	if resp := b.post("/b/"+token+"/cancel", nil); resp.code != http.StatusInternalServerError {
		t.Errorf("POST cancel with the update failing = %d; want 500", resp.code)
	}
}

func TestCancelWithoutACSRFTokenIsRefusedCancellingNothing(t *testing.T) {
	w, id, token, b := booked(t)

	resp := b.do(http.MethodPost, "/b/"+token+"/cancel", nil)
	if resp.code < 400 || resp.code >= 500 || w.record(id).cancelled() {
		t.Fatalf("POST cancel without a token = %d; want a 4xx and still active (.:V11)", resp.code)
	}
}

func TestTheReschedulePageShowsTheSlotsItsOwnFreeInTheBookingZone(t *testing.T) {
	_, _, token, b := booked(t)

	resp := b.get("/b/" + token + "/reschedule?week=2026-12-07")
	if resp.code != http.StatusOK || !resp.has(`<form id="reschedule-form" action="/b/`+token+`/reschedule"`,
		slotID(at(9, 0)), "Times in Europe/Warsaw", "Pick a new time for Intro call",
		`href="/b/`+token+`/reschedule?tz=Europe%2FWarsaw&amp;week=2026-12-14"`) {
		t.Fatalf("GET reschedule = %d %s", resp.code, resp.body)
	}
}

func TestTheReschedulePageTakesTheTzParam(t *testing.T) {
	_, _, token, b := booked(t)

	if resp := b.get("/b/" + token + "/reschedule?week=2026-12-07&tz=UTC"); !resp.has("Times in UTC", ">08:00</button>") {
		t.Fatalf("GET reschedule?tz=UTC = %s", resp.body)
	}
}

func TestTheReschedulePageFallsBackToTheOwnerZoneForABookingZoneGone(t *testing.T) {
	w, id, token, b := booked(t)
	w.exec(`UPDATE bookings SET tz = 'Mars/Olympus' WHERE id = $1`, id)

	if resp := b.get("/b/" + token + "/reschedule"); resp.code != http.StatusOK || !resp.has("Times in Europe/Warsaw") {
		t.Fatalf("GET reschedule = %d %s", resp.code, resp.body)
	}
}

func TestACancelledBookingIsSentBackFromReschedule(t *testing.T) {
	w, id, token, b := booked(t)
	b.get("/")
	w.exec(`UPDATE bookings SET cancelled_at = now() WHERE id = $1`, id)

	for _, resp := range []reply{
		b.get("/b/" + token + "/reschedule"),
		b.post("/b/"+token+"/reschedule", url.Values{startField: {at(10, 0).Format(time.RFC3339)}}),
	} {
		if resp.code != http.StatusSeeOther || resp.loc != "/b/"+token {
			t.Errorf("reschedule of a cancelled booking = %d → %q; want 303 /b/:token", resp.code, resp.loc)
		}
	}

	if rec := w.record(id); !rec.StartAt.Equal(at(9, 0)) || len(w.jobs.all()) != 0 {
		t.Fatal("a cancelled booking moved")
	}
}

func TestRescheduleIs404OnceTheEventTypeIsGone(t *testing.T) {
	w, _, token, b := booked(t)
	b.get("/")
	w.exec(`DELETE FROM event_types`)

	if resp := b.get("/b/" + token + "/reschedule"); resp.code != http.StatusNotFound {
		t.Errorf("GET reschedule = %d; want 404", resp.code)
	}

	if resp := b.post("/b/"+token+"/reschedule", nil); resp.code != http.StatusNotFound {
		t.Errorf("POST reschedule = %d; want 404", resp.code)
	}
}

func TestRescheduleAnswers500WhenItCannotReadTheEventTypeOrSlots(t *testing.T) {
	w, _, token, b := booked(t)
	b.get("/")

	w.cal.err = errBoom

	if resp := b.get("/b/" + token + "/reschedule"); resp.code != http.StatusInternalServerError {
		t.Errorf("GET reschedule with the calendar failing = %d; want 500", resp.code)
	}

	w.b.hours = brokenHours(t)
	if resp := b.get("/b/" + token + "/reschedule"); resp.code != http.StatusInternalServerError {
		t.Errorf("GET reschedule with availability failing = %d; want 500", resp.code)
	}
}

func TestRescheduleMovesTheBooking303SequencePlusOne(t *testing.T) {
	w, id, token, b := booked(t)
	heard := w.listen()

	resp := b.post("/b/"+token+"/reschedule", url.Values{startField: {"2026-12-07T11:00:00+01:00"}})
	if resp.code != http.StatusSeeOther || resp.loc != "/b/"+token {
		t.Fatalf("POST reschedule = %d → %q %s", resp.code, resp.loc, resp.body)
	}

	if rec := w.record(id); !rec.StartAt.Equal(at(11, 0)) || !rec.EndAt.Equal(at(11, 30)) || rec.Sequence != 1 {
		t.Fatalf("moved to %+v; want 11:00-11:30, sequence 1 (.:V7)", rec)
	}

	w.queuedOne(mail.Reschedule, id, token)

	if len(*heard) != 1 || (*heard)[0] != (Event{Name: Rescheduled, ID: id, StartAt: at(11, 0), Sequence: 1}) {
		t.Fatalf("heard %+v; want rescheduled.booking", *heard)
	}
}

func TestRescheduleKeepsTheBuffersAndMayOverlapItsOwnSlot(t *testing.T) {
	w := newWorld(t)
	padded := w.eventType("padded", "Padded", 15, 15, `[]`)
	id, token := w.insert(padded, at(9, 0), adaEmail)

	resp := newBrowser(t, w).post("/b/"+token+"/reschedule", url.Values{startField: {at(9, 30).Format(time.RFC3339)}})

	var before string

	_ = w.db.QueryRow(t.Context(), `SELECT buffer_before::text FROM bookings WHERE id = $1`, id).Scan(&before)
	if resp.code != http.StatusSeeOther || before != "00:15:00" || !w.record(id).StartAt.Equal(at(9, 30)) {
		t.Fatalf("POST reschedule onto its own padding = %d, buffer %s; want 303, buffers kept", resp.code, before)
	}
}

func TestRescheduleIs409ForATakenSlot(t *testing.T) {
	w, id, token, b := booked(t)
	w.insert(w.offering, at(10, 0), "b@example.com")

	resp := b.post("/b/"+token+"/reschedule", url.Values{startField: {at(10, 0).Format(time.RFC3339)}})
	if resp.code != http.StatusConflict || !w.record(id).StartAt.Equal(at(9, 0)) {
		t.Fatalf("POST reschedule onto a booking = %d; want 409, not moved (booking:V2)", resp.code)
	}
}

func TestRescheduleIs409NotA500WhenTheConstraintRefusesTheMove(t *testing.T) {
	w, id, token, b := booked(t)
	b.get("/")

	w.cal.onBusy = func() { w.insert(w.offering, at(10, 0), "b@example.com") }

	resp := b.post("/b/"+token+"/reschedule", url.Values{startField: {at(10, 0).Format(time.RFC3339)}})
	if resp.code != http.StatusConflict || !w.record(id).StartAt.Equal(at(9, 0)) || len(w.jobs.all()) != 0 {
		t.Fatalf("POST reschedule refused by the constraint = %d; want 409, nothing queued (booking:V1)", resp.code)
	}
}

func TestRescheduleIs422ForAStartThatIsNotISO8601(t *testing.T) {
	_, _, token, b := booked(t)

	resp := b.post("/b/"+token+"/reschedule", url.Values{startField: {"tomorrow"}})
	if resp.code != http.StatusUnprocessableEntity || !resp.has(`<p id="problem">`+startAtMessage) {
		t.Fatalf("POST reschedule tomorrow = %d %s; want the 422 problem page", resp.code, resp.body)
	}
}

func TestRescheduleIs503AndMovesNothingWhenGoogleFails(t *testing.T) {
	w, id, token, b := booked(t)
	b.get("/")

	w.cal.err = errGoogle

	resp := b.post("/b/"+token+"/reschedule", url.Values{startField: {at(10, 0).Format(time.RFC3339)}})
	if resp.code != http.StatusServiceUnavailable || !w.record(id).StartAt.Equal(at(9, 0)) {
		t.Fatalf("POST reschedule with Google failing = %d; want 503, not moved (.:V5)", resp.code)
	}
}

func TestRescheduleOfABookingCancelledMeanwhileMovesNothing(t *testing.T) {
	w, id, token, b := booked(t)
	b.get("/")

	w.cal.onBusy = func() { w.exec(`UPDATE bookings SET cancelled_at = now() WHERE id = $1`, id) }

	resp := b.post("/b/"+token+"/reschedule", url.Values{startField: {at(10, 0).Format(time.RFC3339)}})
	if resp.code != http.StatusSeeOther || !w.record(id).StartAt.Equal(at(9, 0)) || len(w.jobs.all()) != 0 {
		t.Fatalf("POST reschedule cancelled meanwhile = %d; want 303, nothing moved or queued", resp.code)
	}
}

func TestRescheduleAnswers500WhenItCannotMove(t *testing.T) {
	w, _, token, b := booked(t)
	b.get("/")

	form := url.Values{startField: {at(10, 0).Format(time.RFC3339)}}

	w.jobs.err = errBoom

	if resp := b.post("/b/"+token+"/reschedule", form); resp.code != http.StatusInternalServerError {
		t.Errorf("POST reschedule with the queue failing = %d; want 500", resp.code)
	}

	w.jobs.err = nil

	w.b.db = failingQuery{DB: w.db, match: "UPDATE bookings"}

	if resp := b.post("/b/"+token+"/reschedule", form); resp.code != http.StatusInternalServerError {
		t.Errorf("POST reschedule with the update failing = %d; want 500", resp.code)
	}
}

// .:V7: SEQUENCE + 1 comes from the row the move locked, so a move that
// races another waits for it and counts on from its SEQUENCE: two moves
// never share one.
func TestTwoRacingMovesNeverShareASequence(t *testing.T) {
	w, pool := committed(t)
	id, _ := w.insert(w.offering, at(9, 0), adaEmail)
	ctx := t.Context()

	first, err := pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}

	defer func() { _ = first.Rollback(context.Background()) }()

	one, err := queries.New(first).MoveBooking(ctx, queries.MoveBookingParams{StartAt: at(10, 0), Now: testNow, ID: id})
	if err != nil {
		t.Fatal(err)
	}

	second := make(chan int32, 1)

	go func() {
		seq, _ := queries.New(pool).MoveBooking(ctx, queries.MoveBookingParams{StartAt: at(11, 0), Now: testNow, ID: id})
		second <- seq
	}()

	time.Sleep(100 * time.Millisecond) // the second move now waits on the row lock.

	err = first.Commit(ctx)
	if err != nil {
		t.Fatal(err)
	}

	if two := <-second; one != 1 || two != 2 || w.record(id).Sequence != 2 {
		t.Fatalf("racing moves answered SEQUENCE %d and %d; want 1 then 2 (.:V7)", one, two)
	}
}
