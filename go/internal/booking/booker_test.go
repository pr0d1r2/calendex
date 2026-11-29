package booking

import (
	"calendex/internal/mail"
	"calendex/internal/slots"
	"context"
	"errors"
	"net/http"
	"net/url"
	"slices"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/riverqueue/river"
	"github.com/riverqueue/river/riverdriver/riverpgxv5"
)

// slotID is the slot button id of a start (root §I).
func slotID(start time.Time) string { return `id="slot-` + strconv.FormatInt(start.Unix(), 10) + `"` }

// bookForm is a valid booking POST for that start.
func bookForm(start time.Time, email string) url.Values {
	return url.Values{
		startField: {start.Format(time.RFC3339)}, "tz": {warsawName}, "name": {" Ada Lovelace "},
		"email": {email},
	}
}

// riverJobs is an insert-only River client: jobs go into the river_job
// table inside the change's transaction.
func riverJobs(t *testing.T) *river.Client[pgx.Tx] {
	t.Helper()

	client, err := river.NewClient(riverpgxv5.New(nil), &river.Config{})
	if err != nil {
		t.Fatal(err)
	}

	return client
}

// queued are the kind, queue, attempts and args of every River job.
func (w *world) queued() []string {
	w.t.Helper()

	rows, err := w.db.Query(w.t.Context(), `SELECT kind || '/' || queue || '/' || max_attempts || '/' ||
		(args->>'id') || '/' || (args->>'kind') FROM river_job ORDER BY id`)
	if err != nil {
		w.t.Fatal(err)
	}

	jobs, err := pgx.CollectRows(rows, pgx.RowTo[string])
	if err != nil {
		w.t.Fatal(err)
	}

	return jobs
}

func TestIndexLinksEachActiveEventType(t *testing.T) {
	w := newWorld(t)
	w.eventType("deep-60", "Deep dive", 0, 0, `[]`)
	w.exec(`UPDATE event_types SET active = false WHERE slug = 'deep-60'`)

	resp := newBrowser(t, w).get("/")
	if resp.code != http.StatusOK ||
		!resp.has(`<li id="event-type-intro-30"><a href="/intro-30">Intro call</a> 30 min</li>`) ||
		resp.has("deep-60") {
		t.Fatalf("GET / = %d %s; want intro-30 linked, the inactive one left out", resp.code, resp.body)
	}
}

func TestIndexAnswers500WhenAvailabilityFails(t *testing.T) {
	w := newWorld(t)
	w.b.hours = brokenHours(t)

	if resp := newBrowser(t, w).get("/"); resp.code != http.StatusInternalServerError {
		t.Fatalf("GET / = %d; want 500", resp.code)
	}
}

func TestTheSlotPageShowsSevenDaysOfSlotButtonsFromWeek(t *testing.T) {
	w := newWorld(t)

	resp := newBrowser(t, w).get("/intro-30?week=2026-12-07&tz=Europe/Warsaw")
	if resp.code != http.StatusOK || !resp.has(slotID(at(9, 0)), slotID(at(16, 30)), `id="day-2026-12-13"`,
		`<p id="time-zone">Times in Europe/Warsaw</p>`, `value="2026-12-07T08:00:00Z"`, `>09:00</button>`) ||
		resp.has(`id="day-2026-12-14"`, "google-notice") {
		t.Fatalf("GET /intro-30 = %d %s", resp.code, resp.body)
	}
}

func TestTheSlotPageKeepsTheSlotIdsInAnotherZoneShowingItsTimes(t *testing.T) {
	w := newWorld(t)

	resp := newBrowser(t, w).get("/intro-30?week=2026-12-07&tz=UTC")
	if !resp.has(slotID(at(9, 0)), `>08:00</button>`, "Times in UTC", `<input value="UTC"`) {
		t.Fatalf("GET /intro-30?tz=UTC = %s; want the same ids, UTC times (.:V4)", resp.body)
	}
}

func TestTheSlotPageStartsTodayInTheOwnerZoneWithoutParams(t *testing.T) {
	w := newWorld(t)

	resp := newBrowser(t, w).get("/intro-30?tz=Mars/Olympus&week=soon")
	if !resp.has(`id="day-2026-12-01"`, `id="day-2026-12-07"`, "Times in Europe/Warsaw") ||
		resp.has(`id="day-2026-12-08"`) {
		t.Fatalf("GET /intro-30 = %s; want 1-7 December in Warsaw", resp.body)
	}
}

func TestTheSlotPageLeavesABookedSlotOut(t *testing.T) {
	w := newWorld(t)
	w.insert(w.offering, at(9, 0), "a@example.com")

	resp := newBrowser(t, w).get("/intro-30?week=2026-12-07")
	if resp.has(slotID(at(9, 0))) || !resp.has(slotID(at(9, 30))) {
		t.Fatalf("GET /intro-30 = %s; want 09:00 gone, 09:30 offered", resp.body)
	}
}

func TestTheSlotPageIs404ForAnUnknownOrInactiveSlug(t *testing.T) {
	w := newWorld(t)
	w.exec(`UPDATE event_types SET active = false`)

	resp := newBrowser(t, w).get("/intro-30")
	if resp.code != http.StatusNotFound || !resp.has(`<p id="problem">`+notFoundMessage+`</p>`) {
		t.Fatalf("GET /intro-30 (inactive) = %d %s; want the 404 problem page", resp.code, resp.body)
	}
}

func TestTheSlotPageShowsTheSlotsWithoutGoogleBusyWithANotice(t *testing.T) {
	w := newWorld(t)
	w.cal.err = errGoogle

	resp := newBrowser(t, w).get("/intro-30?week=2026-12-07")
	if resp.code != http.StatusOK || !resp.has(`id="google-notice"`, slotID(at(9, 0))) {
		t.Fatalf("GET /intro-30 with Google failing = %d %s; want slots and the notice (.:V5)", resp.code, resp.body)
	}
}

func TestTheSlotPageAnswers500ForAnyOtherFailure(t *testing.T) {
	w := newWorld(t)
	b := newBrowser(t, w)

	w.cal.err = errBoom

	if resp := b.get("/intro-30"); resp.code != http.StatusInternalServerError {
		t.Errorf("GET /intro-30 with the calendar failing = %d; want 500", resp.code)
	}

	w.b.hours = brokenHours(t)
	if resp := b.get("/intro-30"); resp.code != http.StatusInternalServerError {
		t.Errorf("GET /intro-30 with availability failing = %d; want 500", resp.code)
	}
}

func TestAFreeSlotIsBooked303ToItsToken(t *testing.T) {
	w := newWorld(t)

	resp := newBrowser(t, w).post("/intro-30/bookings", bookForm(at(9, 0), adaEmail))
	token, found := strings.CutPrefix(resp.loc, "/b/")

	if resp.code != http.StatusSeeOther || !found || len(token) != 43 {
		t.Fatalf("POST = %d → %q; want 303 /b/:token", resp.code, resp.loc)
	}

	rec := w.record(mustID(t, w, resp.loc))
	if !rec.StartAt.Equal(at(9, 0)) || !rec.EndAt.Equal(at(9, 30)) || rec.Name != adaName ||
		rec.TZ != warsawName || rec.Sequence != 0 {
		t.Fatalf("stored %+v; want the slot, the trimmed name, the zone", rec)
	}
}

func TestABookingStoresOnlyTheSHA256OfTheToken(t *testing.T) {
	w := newWorld(t)

	resp := newBrowser(t, w).post("/intro-30/bookings", bookForm(at(9, 0), adaEmail))
	token := strings.TrimPrefix(resp.loc, "/b/")

	var stored string

	_ = w.db.QueryRow(t.Context(), `SELECT token_sha256 FROM bookings`).Scan(&stored)
	if stored != digest(token) {
		t.Fatalf("token_sha256 = %q; want the SHA-256 of the raw token (.:V9)", stored)
	}
}

func TestABookingCopiesTheBuffersAndKeepsOnlyKnownAnswers(t *testing.T) {
	w := newWorld(t)
	w.eventType("chat", "Chat", 15, 10, `[{"key":"topic","label":"Topic","required":true}]`)

	form := bookForm(at(10, 0), adaEmail)
	form.Set("answers[topic]", "  Go  ")
	form.Set("answers[other]", "dropped")

	if resp := newBrowser(t, w).post("/chat/bookings", form); resp.code != http.StatusSeeOther {
		t.Fatalf("POST /chat/bookings = %d %s", resp.code, resp.body)
	}

	var before, after, answers string

	_ = w.db.QueryRow(t.Context(), `SELECT buffer_before::text, buffer_after::text, answers::text FROM bookings`).
		Scan(&before, &after, &answers)

	if before != "00:15:00" || after != "00:10:00" || answers != `{"topic": "Go"}` {
		t.Fatalf("stored buffers %s %s, answers %s", before, after, answers)
	}
}

func TestABookingQueuesTheConfirmationInItsTransactionTheTokenSealed(t *testing.T) {
	w := newWorld(t)
	b := serve(t, w.b, w.db, riverJobs(t))

	resp := b.post("/intro-30/bookings", bookForm(at(9, 0), adaEmail))
	id := w.record(mustID(t, w, resp.loc)).ID
	want := "booking_notice/booking_notice/5/" + strconv.FormatInt(id, 10) + "/confirmation"

	if jobs := w.queued(); len(jobs) != 1 || jobs[0] != want {
		t.Fatalf("queued %q; want one confirmation on booking_notice, 5 attempts (.:V6)", jobs)
	}

	var sealed string

	_ = w.db.QueryRow(t.Context(), `SELECT args->>'sealed' FROM river_job`).Scan(&sealed)

	token, ok := w.b.sealer.unseal(sealed)
	if !ok || "/b/"+token != resp.loc || strings.Contains(sealed, token) {
		t.Fatalf("sealed %q opens to %q, %v; want the token, not in the clear (.:V9)", sealed, token, ok)
	}
}

// mustID is the id of the booking behind a /b/:token location.
func mustID(t *testing.T, w *world, loc string) int64 {
	t.Helper()

	rec, ok, err := w.b.byToken(t.Context(), strings.TrimPrefix(loc, "/b/"))
	if err != nil || !ok {
		t.Fatalf("no booking behind %q: %v", loc, err)
	}

	return rec.ID
}

// .:V8: a listener runs inside the booking's transaction, so what it
// queues (the reminder) commits with the booking or not at all.
func TestABookingIsAnnouncedInsideItsTransaction(t *testing.T) {
	w := newWorld(t)
	heard := w.listen()

	resp := newBrowser(t, w).post("/intro-30/bookings", bookForm(at(9, 0), adaEmail))
	want := Event{Name: Booked, ID: mustID(t, w, resp.loc), StartAt: at(9, 0)}

	if len(*heard) != 1 || (*heard)[0] != want {
		t.Fatalf("heard %+v; want %+v, read back through its transaction", *heard, want)
	}
}

func TestAListenerFailingRollsTheBookingBackWith500(t *testing.T) {
	w := newWorld(t)
	w.b.Follow(func(context.Context, pgx.Tx, Event) error { return errBoom })

	resp := newBrowser(t, w).post("/intro-30/bookings", bookForm(at(9, 0), adaEmail))
	if resp.code != http.StatusInternalServerError || w.count() != 0 {
		t.Fatalf("POST with a failing listener = %d, %d stored; want 500, nothing kept (.:V8)", resp.code, w.count())
	}
}

func TestAnInvalidEmailIs422WithTheSlotPageBookingNothing(t *testing.T) {
	w := newWorld(t)

	resp := newBrowser(t, w).post("/intro-30/bookings", bookForm(at(9, 0), "not-an-email"))
	if resp.code != http.StatusUnprocessableEntity || !resp.has(`<div id="errors">`, "<li>Email is invalid</li>",
		`id="booking-form"`, `value=" Ada Lovelace "`, `value="not-an-email"`) || w.count() != 0 {
		t.Fatalf("POST invalid email = %d %s; want 422 with #errors and what was typed", resp.code, resp.body)
	}
}

func TestAnUnknownZoneIs422ShowingTheOwnerZone(t *testing.T) {
	w := newWorld(t)
	form := bookForm(at(9, 0), adaEmail)
	form.Set("tz", "Mars/Olympus")

	resp := newBrowser(t, w).post("/intro-30/bookings", form)
	if resp.code != http.StatusUnprocessableEntity || !resp.has("<li>Zone is invalid</li>", "Times in Europe/Warsaw") {
		t.Fatalf("POST unknown tz = %d %s", resp.code, resp.body)
	}
}

func TestARequiredQuestionMustBeAnsweredAndTheAnswerIsKept(t *testing.T) {
	w := newWorld(t)
	w.eventType("chat", "Chat", 0, 0, `[{"key":"topic","label":"Topic","required":true}]`)
	b := newBrowser(t, w)

	resp := b.post("/chat/bookings", bookForm(at(9, 0), adaEmail))
	if resp.code != http.StatusUnprocessableEntity || !resp.has("<li>Topic needs an answer</li>") {
		t.Fatalf("POST without the answer = %d %s", resp.code, resp.body)
	}

	form := bookForm(at(9, 0), "not-an-email")
	form.Set("answers[topic]", "Go")

	if resp := b.post("/chat/bookings", form); !resp.has(`value="Go"`) || resp.has("Topic needs an answer") {
		t.Fatalf("POST with the answer = %s; want it kept", resp.body)
	}
}

func TestAnInvalidPOSTAnswers500WhenTheSlotPageFails(t *testing.T) {
	w := newWorld(t)
	b := newBrowser(t, w)
	b.get("/")

	w.cal.err = errBoom

	if resp := b.post("/intro-30/bookings", bookForm(at(9, 0), "x")); resp.code != http.StatusInternalServerError {
		t.Fatalf("POST invalid with the calendar failing = %d; want 500", resp.code)
	}
}

func TestATakenOrOffGridSlotIs409(t *testing.T) {
	w := newWorld(t)
	w.insert(w.offering, at(9, 0), "a@example.com")
	b := newBrowser(t, w)

	for _, start := range []time.Time{at(9, 0), at(9, 15), at(18, 0)} {
		resp := b.post("/intro-30/bookings", bookForm(start, adaEmail))
		if resp.code != http.StatusConflict || !resp.has(`<p id="problem">`+takenMessage) {
			t.Errorf("POST %v = %d %s; want the 409 page (booking:V2)", start, resp.code, resp.body)
		}
	}

	if w.count() != 1 {
		t.Fatalf("%d stored; want the first booking only", w.count())
	}
}

func TestTheConstraintRefusingTheInsertIs409Not500(t *testing.T) {
	w := newWorld(t)
	other := w.eventType("other", "Other", 0, 0, `[]`)
	b := newBrowser(t, w)
	b.get("/")

	// Another booking takes the slot after the free check: as a racing POST.
	w.cal.onBusy = func() { w.insert(other, at(9, 0), "first@example.com") }

	resp := b.post("/intro-30/bookings", bookForm(at(9, 0), adaEmail))
	if resp.code != http.StatusConflict || !resp.has(takenMessage) || w.count() != 1 {
		t.Fatalf("POST refused by the constraint = %d, %d stored; want 409 (booking:V1)", resp.code, w.count())
	}
}

func TestTheConstraintRefusingTheInsertQueuesNothing(t *testing.T) {
	w := newWorld(t)
	b := serve(t, w.b, w.db, riverJobs(t))
	b.get("/")

	w.cal.onBusy = func() { w.insert(w.offering, at(9, 0), "first@example.com") }

	if resp := b.post("/intro-30/bookings", bookForm(at(9, 0), adaEmail)); resp.code != http.StatusConflict ||
		len(w.queued()) != 0 {
		t.Fatalf("POST refused = %d, queued %v; want 409 and no job", resp.code, w.queued())
	}
}

func TestABookingIsUnknownSlug404(t *testing.T) {
	w := newWorld(t)

	if resp := newBrowser(t, w).post("/nope/bookings", bookForm(at(9, 0), adaEmail)); resp.code != http.StatusNotFound {
		t.Fatalf("POST /nope/bookings = %d; want 404", resp.code)
	}
}

func TestABookingIs503AndNothingWhenGoogleFails(t *testing.T) {
	w := newWorld(t)
	w.cal.err = errGoogle

	resp := newBrowser(t, w).post("/intro-30/bookings", bookForm(at(9, 0), adaEmail))
	if resp.code != http.StatusServiceUnavailable || !resp.has(googleMessage) || w.count() != 0 {
		t.Fatalf("POST with Google failing = %d, %d stored; want 503, nothing (.:V5)", resp.code, w.count())
	}
}

func TestABookingAnswers500ForAnyOtherFailure(t *testing.T) {
	w := newWorld(t)
	b := newBrowser(t, w)
	b.get("/")

	w.cal.err = errBoom

	if resp := b.post("/intro-30/bookings", bookForm(at(9, 0), adaEmail)); resp.code != http.StatusInternalServerError {
		t.Errorf("POST with the calendar failing = %d; want 500", resp.code)
	}

	w.cal.err = nil
	w.jobs.err = errBoom

	if resp := b.post("/intro-30/bookings", bookForm(at(9, 0), adaEmail)); resp.code != http.StatusInternalServerError ||
		w.count() != 0 {
		t.Errorf("POST with the job insert failing = %d, %d stored; want 500, rolled back", resp.code, w.count())
	}
}

func TestTheSlugAnswers500WhenAvailabilityFails(t *testing.T) {
	w := newWorld(t)
	b := newBrowser(t, w)
	b.get("/")
	w.b.hours = brokenHours(t)

	if resp := b.post("/intro-30/bookings", bookForm(at(9, 0), adaEmail)); resp.code != http.StatusInternalServerError {
		t.Fatalf("POST with availability failing = %d; want 500", resp.code)
	}
}

func TestInTxReportsBeginInsertAndCommitFailures(t *testing.T) {
	w := newWorld(t)
	s := &site{Booking: w.b, jobs: w.jobs}
	offering, req := w.offering, valid()

	w.b.db = failingDB{}

	_, _, err := s.book(t.Context(), offering, req, at(9, 0), warsaw(t))
	if err == nil {
		t.Error("book on a failing database = nil error")
	}

	w.b.db = w.db
	offering.DurationMin = -30 // end before start: the check constraint refuses it.

	_, _, err = s.book(t.Context(), offering, req, at(9, 0), warsaw(t))
	if err == nil || taken(err) {
		t.Errorf("book refused by a check = %v; want a plain error", err)
	}

	w.b.db = commitFailing{w.db}

	_, _, err = s.book(t.Context(), w.offering, req, at(9, 0), warsaw(t))
	if !errors.Is(err, errBoom) {
		t.Errorf("book whose commit fails = %v; want errBoom", err)
	}
}

func TestBookingWithoutACSRFTokenIsRefusedBookingNothing(t *testing.T) {
	w := newWorld(t)
	b := newBrowser(t, w)

	resp := b.do(http.MethodPost, "/intro-30/bookings", bookForm(at(9, 0), adaEmail))
	if resp.code < 400 || resp.code >= 500 || w.count() != 0 {
		t.Fatalf("POST without a token = %d, %d stored; want a 4xx and nothing (.:V11)", resp.code, w.count())
	}
}

// The root V2 race on a committed world: 50 POSTs for one slot at once,
// all past the free check before any inserts, so the exclusion
// constraint alone settles it, in real PostgreSQL transactions.
func TestFiftyConcurrentPOSTsForOneSlotGiveOne303AndFortyNine409(t *testing.T) {
	const racers = 50

	w, pool := committed(t)

	b := serve(t, w.b, pool, riverJobs(t))
	b.get("/") // the session and its CSRF token, shared by every racer.

	var gate sync.WaitGroup

	gate.Add(racers)

	w.cal.onBusy = func() { gate.Done(); gate.Wait() }

	codes := make(chan int, racers)

	for i := range racers {
		go func() { codes <- b.raw(bookForm(at(9, 0), "racer"+strconv.Itoa(i)+"@example.com")) }()
	}

	counts := map[int]int{}
	for range racers {
		counts[<-codes]++
	}

	if counts[http.StatusSeeOther] != 1 || counts[http.StatusConflict] != racers-1 || w.count() != 1 ||
		len(w.queued()) != 1 {
		t.Fatalf("answers %v, %d stored, %d queued; want 1 × 303, 49 × 409, one booking, one job (.:V2)",
			counts, w.count(), len(w.queued()))
	}
}

// raw POSTs the form to /intro-30/bookings with the browser's session
// and token, safe to call from many goroutines; its status, or 0.
func (b *browser) raw(form url.Values) int {
	form.Set("authenticity_token", b.csrf)

	req, _ := http.NewRequestWithContext(b.t.Context(), http.MethodPost, b.server.URL+"/intro-30/bookings",
		strings.NewReader(form.Encode()))
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")

	resp, err := b.client.Do(req)
	if err != nil {
		return 0
	}

	_ = resp.Body.Close()

	return resp.StatusCode
}

func TestTheNoticeKindsAreMails(t *testing.T) {
	t.Parallel()

	if mail.Confirmation != "confirmation" || mail.Reschedule != "reschedule" || mail.Cancel != "cancel" {
		t.Fatal("mail kinds differ from the rails notice kinds")
	}
}

func TestInTxRunsADeadlockedChangeAgainAtMostThreeTimes(t *testing.T) {
	w := newWorld(t)
	deadlock := &pgconn.PgError{Code: deadlockDetected}

	runs := 0

	err := w.b.inTx(t.Context(), func(context.Context, pgx.Tx) error {
		runs++
		if runs < 2 {
			return deadlock
		}

		return nil
	})
	if err != nil || runs != 2 {
		t.Fatalf("inTx after one deadlock = %v in %d runs; want nil in 2", err, runs)
	}

	runs = 0
	err = w.b.inTx(t.Context(), func(context.Context, pgx.Tx) error {
		runs++

		return deadlock
	})

	if !taken(err) || runs != 3 {
		t.Fatalf("inTx always deadlocked = %v in %d runs; want taken after 3", err, runs)
	}
}

// specDate is the spec Monday, the date at() is on.
const specDate = "2026-12-07"

// lockSQL is the day lock, the same SQL in every build (root V2, root B8).
const lockSQL = "SELECT pg_advisory_xact_lock(hashtext('calendex:booking:' || $1::text))"

// statement is one SQL statement a transaction sent, with its arguments.
type statement struct {
	sql  string
	args []any
}

// recordingDB is a database recording what its transactions send.
type recordingDB struct {
	DB

	sent *[]statement
}

//nolint:ireturn // pgx.Tx is pgx's own transaction type, an interface.
func (r recordingDB) Begin(ctx context.Context) (pgx.Tx, error) {
	tx, err := r.DB.Begin(ctx)

	return recordingTx{Tx: tx, sent: r.sent}, err //nolint:wrapcheck // a pass-through fake.
}

type recordingTx struct {
	pgx.Tx

	sent *[]statement
}

func (r recordingTx) Exec(ctx context.Context, sql string, args ...any) (pgconn.CommandTag, error) {
	*r.sent = append(*r.sent, statement{sql, args})

	return r.Tx.Exec(ctx, sql, args...) //nolint:wrapcheck // a pass-through fake.
}

//nolint:ireturn // pgx.Row is pgx's own row type, an interface.
func (r recordingTx) QueryRow(ctx context.Context, sql string, args ...any) pgx.Row {
	*r.sent = append(*r.sent, statement{sql, args})

	return r.Tx.QueryRow(ctx, sql, args...)
}

// lockedDays are the dates of the leading day locks sent, in order.
func lockedDays(sent []statement) []string {
	var dates []string

	for _, st := range sent {
		if !strings.Contains(st.sql, lockSQL) {
			break
		}

		dates = append(dates, st.args[0].(string)) //nolint:forcetypeassert // LockBookingDay takes a string.
	}

	return dates
}

// Root V2, root B8, booking B3: the insert's transaction first locks the
// UTC date of its padded range, then inserts.
func TestABookingLocksItsDateFirstThenInserts(t *testing.T) {
	w := newWorld(t)
	s := &site{Booking: w.b, jobs: w.jobs}

	var sent []statement

	w.b.db = recordingDB{DB: w.db, sent: &sent}

	_, _, err := s.book(t.Context(), w.offering, valid(), at(9, 0), warsaw(t))
	if err != nil {
		t.Fatal(err)
	}

	if got := lockedDays(sent); !slices.Equal(got, []string{specDate}) || len(sent) < 2 ||
		!strings.Contains(sent[1].sql, "INSERT INTO bookings") {
		t.Fatalf("book locked %v then sent %d statements; want 2026-12-07, then the insert", got, len(sent))
	}
}

// A move locks the dates of its old and new padded ranges, ascending,
// each once, then updates.
func TestAMoveLocksTheOldAndNewDatesAscendingThenUpdates(t *testing.T) {
	w := newWorld(t)
	s := &site{Booking: w.b, jobs: w.jobs}

	_, id, err := s.book(t.Context(), w.offering, valid(), at(9, 0).AddDate(0, 0, 2), warsaw(t))
	if err != nil {
		t.Fatal(err)
	}

	var sent []statement

	w.b.db = recordingDB{DB: w.db, sent: &sent}

	moved, err := s.move(t.Context(), w.record(id), at(9, 0), "tok")
	if err != nil || !moved {
		t.Fatalf("move = %v, %v", moved, err)
	}

	if got := lockedDays(sent); !slices.Equal(got, []string{specDate, "2026-12-09"}) || len(sent) < 3 ||
		!strings.Contains(sent[2].sql, "UPDATE bookings") {
		t.Fatalf("move locked %v; want 2026-12-07, 2026-12-09, then the update", got)
	}
}

// A failing day lock fails the write: nothing booked, nothing moved.
func TestABookingOrMoveWhoseDayLockFailsFails(t *testing.T) {
	w := newWorld(t)
	s := &site{Booking: w.b, jobs: w.jobs}

	_, id, err := s.book(t.Context(), w.offering, valid(), at(9, 0), warsaw(t))
	if err != nil {
		t.Fatal(err)
	}

	w.b.db = failingExec{DB: w.db, match: "pg_advisory"}

	_, _, err = s.book(t.Context(), w.offering, valid(), at(11, 0), warsaw(t))
	if !errors.Is(err, errBoom) {
		t.Errorf("book with the lock failing = %v; want errBoom", err)
	}

	moved, err := s.move(t.Context(), w.record(id), at(10, 0), "tok")
	if !errors.Is(err, errBoom) || moved {
		t.Errorf("move with the lock failing = %v, %v; want errBoom, not moved", moved, err)
	}
}

func TestLockDatesAreTheUTCDatesAPaddedRangeTouchesAscendingOnce(t *testing.T) {
	t.Parallel()

	late := slots.Interval{
		Start: time.Date(2026, 12, 6, 23, 45, 0, 0, time.UTC), End: time.Date(2026, 12, 8, 0, 15, 0, 0, time.UTC),
	}
	early := slots.Interval{Start: at(9, 0).AddDate(0, 0, -1), End: at(9, 30).AddDate(0, 0, -1)}
	midnight := slots.Interval{
		Start: time.Date(2026, 12, 9, 23, 30, 0, 0, time.UTC), End: time.Date(2026, 12, 10, 0, 0, 0, 0, time.UTC),
	}

	got := lockDates(late, early, midnight)
	if want := []string{"2026-12-06", specDate, "2026-12-08", "2026-12-09"}; !slices.Equal(got, want) {
		t.Fatalf("lockDates = %v; want %v (a range ending at midnight leaves the next date out)", got, want)
	}
}

// The lock is held in pg_locks under hashtext of its key until the
// transaction ends.
func TestTheTransactionHoldsTheDayLock(t *testing.T) {
	w := newWorld(t)

	tx, err := w.db.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}

	defer func() { _ = tx.Rollback(t.Context()) }()

	err = lockDays(t.Context(), tx, slots.Interval{Start: at(9, 0), End: at(9, 30)})
	if err != nil {
		t.Fatal(err)
	}

	var held bool

	err = tx.QueryRow(t.Context(), `SELECT EXISTS (
		SELECT 1 FROM pg_locks WHERE locktype = 'advisory' AND pid = pg_backend_pid() AND objsubid = 1
		AND ((classid::bigint << 32) | objid::bigint) = hashtext('calendex:booking:2026-12-07')::bigint)`).Scan(&held)
	if err != nil || !held {
		t.Fatalf("day lock held = %v, %v; want true", held, err)
	}

	failing := execFailingTx{Tx: tx, match: "pg_advisory"}

	err = lockDays(t.Context(), failing, slots.Interval{Start: at(9, 0), End: at(9, 30)})
	if !errors.Is(err, errBoom) {
		t.Errorf("lockDays with the lock failing = %v; want errBoom", err)
	}
}
