package calendar

import (
	"cmp"
	"errors"
	"net/http"
	"os"
	"strings"
	"testing"
	"time"
)

// The bodies the invite sends (rails calendar spec support).
const (
	updateBody = `{"summary":"Intro call","start":{"dateTime":"2026-01-05T10:00:00Z"},` +
		`"end":{"dateTime":"2026-01-05T10:30:00Z"},"attendees":[{"email":"booker@example.com"}]}`
	insertBody = `{"summary":"Intro call","start":{"dateTime":"2026-01-05T10:00:00Z"},` +
		`"end":{"dateTime":"2026-01-05T10:30:00Z"},"attendees":[{"email":"booker@example.com"}],` +
		`"conferenceData":{"createRequest":{"requestId":"42","conferenceSolutionKey":{"type":"hangoutsMeet"}}}}`
)

// connectedAPI is the API client of a fresh connected credential on g.
func connectedAPI(t *testing.T, g *google) *api {
	t.Helper()

	c, _ := newCalendar(t, g)
	connect(t, c)

	client, err := c.api(t.Context())
	if err != nil {
		t.Fatal(err)
	}

	return client
}

func busyWeek(t *testing.T, a *api) ([]Interval, error) {
	t.Helper()

	from, to := week()

	return a.busy(t.Context(), from, to)
}

func TestBusyAsksFreeBusyOfThePrimaryCalendarForTheRange(t *testing.T) {
	t.Parallel()

	g := newGoogle(t)

	_, err := busyWeek(t, connectedAPI(t, g))
	if err != nil {
		t.Fatal(err)
	}

	call := g.taken(freeBusyRoute)[0]
	want := `{"timeMin":"2026-01-05T00:00:00Z","timeMax":"2026-01-12T00:00:00Z","items":[{"id":"primary"}]}`

	if call.body != want || call.auth != "Bearer "+goodToken || call.ctype != "application/json" {
		t.Fatalf("freeBusy got %+v; want %s with the bearer", call, want)
	}
}

func TestBusySendsTheRangeInUTC(t *testing.T) {
	t.Parallel()

	g := newGoogle(t)
	warsaw, _ := time.LoadLocation("Europe/Warsaw")
	from := time.Date(2026, 1, 5, 1, 0, 0, 0, warsaw)

	_, err := connectedAPI(t, g).busy(t.Context(), from, from.Add(time.Hour))
	if err != nil {
		t.Fatal(err)
	}

	if body := g.taken(freeBusyRoute)[0].body; !strings.Contains(body, `"timeMin":"2026-01-05T00:00:00Z"`) {
		t.Fatalf("freeBusy body = %s; want timeMin in UTC", body)
	}
}

// .:V5: the fixture's busy list, as UTC intervals.
func TestBusyAnswersEveryIntervalOfTheFixtureWeek(t *testing.T) {
	t.Parallel()

	busy, err := busyWeek(t, connectedAPI(t, newGoogle(t)))
	first := Interval{
		Start: time.Date(2026, 1, 5, 10, 0, 0, 0, time.UTC), End: time.Date(2026, 1, 5, 11, 0, 0, 0, time.UTC),
	}

	if err != nil || len(busy) != 5 || busy[0] != first || busy[4].End.Location() != time.UTC {
		t.Fatalf("busy() = %v, %v; want the 5 fixture intervals, UTC", busy, err)
	}
}

func TestBusyIsEmptyWhenGoogleListsNoneForTheCalendar(t *testing.T) {
	t.Parallel()

	g := newGoogle(t)
	g.set(freeBusyRoute, http.StatusOK, []byte(`{"calendars":{}}`))

	busy, err := busyWeek(t, connectedAPI(t, g))
	if err != nil || len(busy) != 0 {
		t.Fatalf("busy() = %v, %v; want none", busy, err)
	}
}

func TestBusyIsErrGoogleOnA500(t *testing.T) {
	t.Parallel()

	g := newGoogle(t)
	g.set(freeBusyRoute, http.StatusInternalServerError, fixture(t, "error-500"))

	_, err := busyWeek(t, connectedAPI(t, g))
	if !errors.Is(err, ErrGoogle) || !strings.HasSuffix(err.Error(), "Google answered 500") {
		t.Fatalf("busy() error = %v; want ErrGoogle, Google answered 500", err)
	}
}

func TestBusyIsErrGoogleForAnAnswerOfAnotherShape(t *testing.T) {
	t.Parallel()

	g := newGoogle(t)
	g.set(freeBusyRoute, http.StatusOK, []byte(`{"calendars":{"primary":{"busy":[{"start":"soon"}]}}}`))

	_, err := busyWeek(t, connectedAPI(t, g))
	if !errors.Is(err, ErrGoogle) {
		t.Fatalf("busy() error = %v; want ErrGoogle", err)
	}
}

// expired answers 401 to the stored access token, as the fake Google
// does to an expired one.
func expired(t *testing.T) *google {
	t.Helper()

	g := newGoogle(t)
	g.set(freeBusyRoute+" Bearer "+goodToken, http.StatusUnauthorized, fixture(t, "error-401"))

	return g
}

// calendar:V2, .:V10: one refresh, then one retry with the new token.
func TestAnExpiredTokenIsRefreshedOnceAndTheCallRetried(t *testing.T) {
	t.Parallel()

	g := expired(t)

	busy, err := busyWeek(t, connectedAPI(t, g))
	calls := g.taken(freeBusyRoute)

	if err != nil || len(busy) != 5 || len(calls) != 2 || calls[1].auth != "Bearer "+freshToken ||
		calls[1].body != calls[0].body || len(g.taken(tokenRoute)) != 1 {
		t.Fatalf("busy() = %d, %v after %+v; want the retry with the refreshed token", len(busy), err, calls)
	}
}

func TestTheRefreshedTokenIsKept(t *testing.T) {
	t.Parallel()

	g := expired(t)
	c, _ := newCalendar(t, g)
	connect(t, c)

	from, to := week()

	_, err := c.Busy(t.Context(), from, to)
	if err != nil {
		t.Fatal(err)
	}

	if cred, _ := c.current(t.Context()); cred.accessToken != freshToken {
		t.Fatalf("stored access token = %q; want the refreshed one", cred.accessToken)
	}
}

// calendar:V2: a second 401 is an error, and there is no second refresh.
func TestASecond401IsErrGoogleWithoutAnotherRefresh(t *testing.T) {
	t.Parallel()

	g := expired(t)
	g.set(freeBusyRoute, http.StatusUnauthorized, fixture(t, "error-401"))

	_, err := busyWeek(t, connectedAPI(t, g))
	if !errors.Is(err, ErrGoogle) || !strings.HasSuffix(err.Error(), "Google answered 401") ||
		len(g.taken(tokenRoute)) != 1 || len(g.taken(freeBusyRoute)) != 2 {
		t.Fatalf("busy() error = %v after %d refreshes; want ErrGoogle 401, one refresh", err,
			len(g.taken(tokenRoute)))
	}
}

func TestARefusedRefreshIsErrGoogle(t *testing.T) {
	t.Parallel()

	g := expired(t)
	g.set(tokenRoute, http.StatusBadRequest, []byte(`{"error":"invalid_grant"}`))

	_, err := busyWeek(t, connectedAPI(t, g))
	if !errors.Is(err, ErrGoogle) || !strings.HasSuffix(err.Error(), "Google answered 400") {
		t.Fatalf("busy() error = %v; want ErrGoogle, Google answered 400", err)
	}
}

func TestARefreshWithoutAnAccessTokenIsAnError(t *testing.T) {
	t.Parallel()

	g := expired(t)
	g.set(tokenRoute, http.StatusOK, []byte(`{"expires_in":3599}`))

	_, err := busyWeek(t, connectedAPI(t, g))
	if !errors.Is(err, errIncompleteToken) {
		t.Fatalf("busy() error = %v; want errIncompleteToken", err)
	}
}

func TestACallToABadAPIBaseIsErrGoogle(t *testing.T) {
	t.Parallel()

	a := connectedAPI(t, newGoogle(t))
	a.calendar.cfg.APIBase = badURL

	_, err := busyWeek(t, a)
	if !errors.Is(err, ErrGoogle) {
		t.Fatalf("busy() error = %v; want ErrGoogle", err)
	}
}

// .:V6: the insert asks a Meet conference keyed by the booking id.
func TestInsertEventSendsTheEventWithAMeetRequest(t *testing.T) {
	t.Parallel()

	g := newGoogle(t)

	event, err := connectedAPI(t, g).insertEvent(t.Context(), invite())
	if err != nil || *event != (Event{ID: eventID, MeetURL: meetURL}) {
		t.Fatalf("insertEvent() = %+v, %v; want the fixture's id and Meet link", event, err)
	}

	call := g.taken(insertRoute)[0]
	if call.uri != "/calendar/v3/calendars/primary/events?conferenceDataVersion=1" || call.body != insertBody {
		t.Fatalf("insert sent %s %s; want %s", call.uri, call.body, insertBody)
	}
}

func TestInsertEventIsErrGoogleWhenGoogleFailsIt(t *testing.T) {
	t.Parallel()

	g := newGoogle(t)
	g.set(insertRoute, http.StatusInternalServerError, fixture(t, "error-500"))

	_, err := connectedAPI(t, g).insertEvent(t.Context(), invite())
	if !errors.Is(err, ErrGoogle) {
		t.Fatalf("insertEvent() error = %v; want ErrGoogle", err)
	}
}

func TestAnEventAnswerOfAnotherShapeIsErrGoogle(t *testing.T) {
	t.Parallel()

	g := newGoogle(t)
	g.set(insertRoute, http.StatusOK, []byte(`{"id":1}`))

	_, err := connectedAPI(t, g).insertEvent(t.Context(), invite())
	if !errors.Is(err, ErrGoogle) {
		t.Fatalf("insertEvent() error = %v; want ErrGoogle", err)
	}
}

// .:V6: an inserted event without an id is a malformed reply: nothing
// could ever update or delete it.
func TestAnInsertAnswerWithoutAnIDIsErrGoogle(t *testing.T) {
	t.Parallel()

	g := newGoogle(t)
	g.set(insertRoute, http.StatusOK, []byte(`{"hangoutLink":"https://meet.google.com/x"}`))

	_, err := connectedAPI(t, g).insertEvent(t.Context(), invite())
	if !errors.Is(err, ErrGoogle) {
		t.Fatalf("insertEvent() error = %v; want ErrGoogle", err)
	}
}

func TestAnEventWithoutAMeetLinkHasNone(t *testing.T) {
	t.Parallel()

	g := newGoogle(t)
	g.set(insertRoute, http.StatusOK, []byte(`{"id":"e"}`))

	event, err := connectedAPI(t, g).insertEvent(t.Context(), invite())
	if err != nil || *event != (Event{ID: "e"}) {
		t.Fatalf("insertEvent() = %+v, %v; want no Meet link", event, err)
	}
}

// .:V7: update patches the same fields, without conferenceData.
func TestUpdateEventPatchesTheEscapedEventToTheInvite(t *testing.T) {
	t.Parallel()

	g := newGoogle(t)
	g.set("PATCH /calendar/v3/calendars/primary/events/ev%2F1%20x", http.StatusOK, fixture(t, "event"))

	event, err := connectedAPI(t, g).updateEvent(t.Context(), "ev/1 x", invite())
	if err != nil || event.ID != eventID {
		t.Fatalf("updateEvent() = %+v, %v; want the fixture event", event, err)
	}

	call := g.all()[0]
	if call.method != http.MethodPatch || call.uri != "/calendar/v3/calendars/primary/events/ev%2F1%20x" ||
		call.body != updateBody {
		t.Fatalf("update sent %s %s %s; want PATCH of %s", call.method, call.uri, call.body, updateBody)
	}
}

func TestDeleteEventDeletesWithoutABody(t *testing.T) {
	t.Parallel()

	g := newGoogle(t)

	err := connectedAPI(t, g).deleteEvent(t.Context(), eventID)

	all := g.all()
	if err != nil || len(all) != 1 || all[0].method != http.MethodDelete || all[0].body != "" {
		t.Fatalf("deleteEvent() = %v after %+v; want one DELETE, no body", err, all)
	}
}

func TestDeleteEventIsErrGoogleWhenGoogleFailsIt(t *testing.T) {
	t.Parallel()

	g := newGoogle(t)
	g.set("DELETE /calendar/v3/calendars/primary/events/"+eventID, http.StatusInternalServerError, []byte(`{}`))

	err := connectedAPI(t, g).deleteEvent(t.Context(), eventID)
	if !errors.Is(err, ErrGoogle) {
		t.Fatalf("deleteEvent() error = %v; want ErrGoogle", err)
	}
}

// .:V6: deleting an event Google no longer has is done, so a retried
// cancel never fails on its own earlier delete.
func TestDeletingAGoneEventIsDone(t *testing.T) {
	t.Parallel()

	for _, status := range []int{http.StatusNotFound, http.StatusGone} {
		g := newGoogle(t)
		g.set("DELETE /calendar/v3/calendars/primary/events/"+eventID, status, []byte(`{}`))

		err := connectedAPI(t, g).deleteEvent(t.Context(), eventID)
		if err != nil {
			t.Errorf("deleteEvent() of a gone event (%d) = %v; want done", status, err)
		}
	}
}

func TestEventPathEscapesAsERBURLEncode(t *testing.T) {
	t.Parallel()

	if got := eventPath("a b/c:d@e+f~g"); got != "/calendars/primary/events/a%20b%2Fc%3Ad%40e%2Bf~g" {
		t.Fatalf("eventPath() = %s", got)
	}
}

func TestUTCIsISO8601InWholeSeconds(t *testing.T) {
	t.Parallel()

	warsaw, _ := time.LoadLocation("Europe/Warsaw")
	if got := utc(time.Date(2026, 7, 1, 12, 0, 0, 500, warsaw)); got != "2026-07-01T10:00:00Z" {
		t.Fatalf("utc() = %s", got)
	}
}

// smokeCalendar is a calendar on the real fake Google (root C5), at
// GOOGLE_API_BASE (default localhost:3110), connected with the code the
// expired login hint gives, so its access token is expired.
func smokeCalendar(t *testing.T) *Calendar {
	t.Helper()

	base := cmp.Or(os.Getenv("GOOGLE_API_BASE"), DefaultGoogleBase)
	c := New(testConfig(base), txDB(t))

	tok, err := c.exchange(t.Context(), "fake-code-expired")
	if err != nil || tok.AccessToken != expiredHint {
		t.Fatalf("exchange(expired code) = %+v, %v; is the fake Google up on %s?", tok, err, base)
	}

	err = c.store(t.Context(), tok)
	if err != nil {
		t.Fatal(err)
	}

	return c
}

// Rails calendar B1: a test double can hide what the real exchange needs.
// Against the real fake Google, the expired token is refreshed, then busy,
// insert, update, delete and revoke go through, and a [fail] insert fails.
func TestSmokeTheRealFakeGoogle(t *testing.T) {
	t.Parallel()

	c := smokeCalendar(t)
	ctx := t.Context()
	from, to := week()

	busy, busyErr := c.Busy(ctx, from, to)
	cred, _ := c.current(ctx)
	event, insertErr := c.InsertEvent(ctx, invite())

	if busyErr != nil || len(busy) == 0 || cred.accessToken != freshToken || insertErr != nil ||
		!strings.HasPrefix(event.MeetURL, "https://meet.google.com/") {
		t.Fatalf("against the fake Google: busy %v, %v; token %q; insert %+v, %v", busy, busyErr,
			cred.accessToken, event, insertErr)
	}

	_, updateErr := c.UpdateEvent(ctx, event.ID, invite())
	deleteErr := c.DeleteEvent(ctx, event.ID)
	revokeErr := c.revoke(ctx, cred.refreshToken)

	failing := invite()
	failing.Summary = "Intro call [fail]"
	_, failErr := c.InsertEvent(ctx, failing)

	if errors.Join(updateErr, deleteErr, revokeErr) != nil || !errors.Is(failErr, ErrGoogle) {
		t.Fatalf("against the fake Google: update %v, delete %v, revoke %v, [fail] insert %v",
			updateErr, deleteErr, revokeErr, failErr)
	}
}
