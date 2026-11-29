package calendar

import (
	"calendex/internal/testdb"
	"context"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

// Test words goconst wants named.
const (
	goodToken     = "ya29.good"
	freshToken    = "ya29.fake-access-token" //nolint:gosec // token.json's forged access token.
	storedRefresh = "1//r"
	fakeRefresh   = "1//fake-refresh-token" // token.json's refresh token.
	freeBusyRoute = "POST /calendar/v3/freeBusy"
	tokenRoute    = "POST /token"
	revokeRoute   = "POST /revoke"
	insertRoute   = "POST /calendar/v3/calendars/primary/events"
	eventID       = "fakeevent0000000000000000" // event.json's id.
	meetURL       = "https://meet.google.com/aaa-bbbb-ccc"
	redirectURI   = "http://localhost:3103/oauth/callback"
	expiredHint   = "expired"   // the fake Google's login hint and access token.
	fakeCode      = "fake-code" // the code the fake Google's authorize hands out.
)

var errBoom = errors.New("boom")

// fixture is the bytes of fixtures/google/<name>.json, the files the fake
// Google serves (root C5): tests answer with exactly those.
func fixture(t *testing.T, name string) []byte {
	t.Helper()

	//nolint:gosec // G304: a fixture name from this package's own tests.
	body, err := os.ReadFile(filepath.Join("..", "..", "..", "fixtures", "google", name+".json"))
	if err != nil {
		t.Fatal(err)
	}

	return body
}

// answer is what the test Google says to one request.
type answer struct {
	status int
	body   []byte
}

// seen is one request the test Google took.
type seen struct {
	method, uri, auth, ctype, body string
}

// google is an httptest stand-in for the fake Google, answering the
// fixtures by default; a test overrides a route ("METHOD /path"), or a
// route for one bearer token ("METHOD /path Bearer tok"), with set.
type google struct {
	server *httptest.Server

	mu      sync.Mutex
	answers map[string]answer
	calls   []seen
}

func newGoogle(t *testing.T) *google {
	t.Helper()

	event := answer{http.StatusOK, fixture(t, "event")}
	g := &google{answers: map[string]answer{
		tokenRoute:    {http.StatusOK, fixture(t, "token")},
		revokeRoute:   {http.StatusOK, nil},
		freeBusyRoute: {http.StatusOK, fixture(t, "freebusy")},
		insertRoute:   event,
		"PATCH /calendar/v3/calendars/primary/events/" + eventID:  event,
		"DELETE /calendar/v3/calendars/primary/events/" + eventID: {http.StatusNoContent, nil},
	}}
	g.server = httptest.NewServer(http.HandlerFunc(g.serve))
	t.Cleanup(g.server.Close)

	return g
}

func (g *google) serve(w http.ResponseWriter, r *http.Request) {
	body, _ := io.ReadAll(r.Body)
	route := r.Method + " " + r.URL.EscapedPath()

	g.mu.Lock()
	g.calls = append(g.calls, seen{
		method: r.Method, uri: r.URL.RequestURI(), auth: r.Header.Get("Authorization"),
		ctype: r.Header.Get("Content-Type"), body: string(body),
	})

	reply, ok := g.answers[route+" "+r.Header.Get("Authorization")]
	if !ok {
		reply, ok = g.answers[route]
	}
	g.mu.Unlock()

	if !ok {
		http.NotFound(w, r)

		return
	}

	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(reply.status)
	_, _ = w.Write(reply.body)
}

// set makes route answer status with body from now on.
func (g *google) set(route string, status int, body []byte) {
	g.mu.Lock()
	defer g.mu.Unlock()

	g.answers[route] = answer{status, body}
}

// taken is every request so far whose "METHOD /path" is route.
func (g *google) taken(route string) []seen {
	g.mu.Lock()
	defer g.mu.Unlock()

	var out []seen

	for _, call := range g.calls {
		path, _, _ := strings.Cut(call.uri, "?")
		if call.method+" "+path == route {
			out = append(out, call)
		}
	}

	return out
}

// all is every request so far.
func (g *google) all() []seen {
	g.mu.Lock()
	defer g.mu.Unlock()

	return append([]seen(nil), g.calls...)
}

// txDB is a transaction on the package database, rolled back when the
// test ends, so parallel tests never see each other's credential.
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

// testConfig points every base at base, with a fixed secret.
func testConfig(base string) Config {
	return Config{
		APIBase: base, OAuthBase: base, ClientID: DefaultClientID, ClientSecret: DefaultClientSecret,
		RedirectURI: redirectURI, SecretKey: "test-secret",
	}
}

// newCalendar is the node over a test transaction, talking to g.
//
//nolint:ireturn // pgx.Tx is pgx's own transaction type, an interface.
func newCalendar(t *testing.T, g *google) (*Calendar, pgx.Tx) {
	t.Helper()

	tx := txDB(t)

	return New(testConfig(g.server.URL), tx), tx
}

// connect stores a credential with the access token goodToken and the
// refresh token storedRefresh.
func connect(t *testing.T, c *Calendar) {
	t.Helper()

	err := c.store(t.Context(), token{AccessToken: goodToken, ExpiresIn: 3599, RefreshToken: storedRefresh})
	if err != nil {
		t.Fatal(err)
	}
}

// failingDB fails every query with errBoom.
type failingDB struct{}

func (failingDB) Exec(context.Context, string, ...any) (pgconn.CommandTag, error) {
	return pgconn.CommandTag{}, errBoom
}

//nolint:ireturn // pgx.Rows is pgx's own rows type, an interface.
func (failingDB) Query(context.Context, string, ...any) (pgx.Rows, error) { return nil, errBoom }

//nolint:ireturn // pgx.Row is pgx's own row type, an interface.
func (failingDB) QueryRow(context.Context, string, ...any) pgx.Row { return failingRow{} }

type failingRow struct{}

func (failingRow) Scan(...any) error { return errBoom }

// week is Monday 5 to Monday 12 January 2026, the freebusy fixture's.
func week() (time.Time, time.Time) {
	return time.Date(2026, 1, 5, 0, 0, 0, 0, time.UTC), time.Date(2026, 1, 12, 0, 0, 0, 0, time.UTC)
}

// invite is the event fixture's: booking 42, Monday 5 January 2026,
// 10:00-10:30 UTC.
func invite() Invite {
	return Invite{
		ID: 42, Summary: "Intro call", Email: "booker@example.com",
		StartAt: time.Date(2026, 1, 5, 10, 0, 0, 0, time.UTC), EndAt: time.Date(2026, 1, 5, 10, 30, 0, 0, time.UTC),
	}
}

func TestNewTakesTheConfigAndTheTwoSecondTimeout(t *testing.T) {
	t.Parallel()

	c := New(testConfig("http://g"), nil)
	if c.cfg.APIBase != "http://g" || c.http.Timeout != 2*time.Second || Timeout != 2*time.Second {
		t.Fatalf("New() = %+v, timeout %v; want the config and 2 s (calendar:V3)", c.cfg, c.http.Timeout)
	}

	if since := time.Since(c.now()); since < 0 || since > time.Minute {
		t.Fatalf("New().now() is %v from the wall clock; want time.Now", since)
	}

	plain, err := c.sealer.open(newSealer("test-secret").seal("x"))
	if err != nil || plain != "x" {
		t.Fatalf("New() sealer opens %q, %v; want the secret's key", plain, err)
	}
}

func TestConnectedFollowsTheCredential(t *testing.T) {
	t.Parallel()

	c, _ := newCalendar(t, newGoogle(t))

	before, err := c.Connected(t.Context())
	if err != nil || before {
		t.Fatalf("Connected() = %v, %v before connecting; want false", before, err)
	}

	connect(t, c)

	after, err := c.Connected(t.Context())
	if err != nil || !after {
		t.Fatalf("Connected() = %v, %v after connecting; want true", after, err)
	}
}

func TestConnectedReportsADatabaseError(t *testing.T) {
	t.Parallel()

	_, err := New(testConfig("http://g"), failingDB{}).Connected(t.Context())
	if !errors.Is(err, errBoom) {
		t.Fatalf("Connected() error = %v; want the database's", err)
	}
}

// Not connected is not an error: nothing is asked of Google.
func TestWithoutACalendarNothingIsAskedOfGoogle(t *testing.T) {
	t.Parallel()

	g := newGoogle(t)
	c, _ := newCalendar(t, g)
	ctx := t.Context()
	from, to := week()

	busy, busyErr := c.Busy(ctx, from, to)
	inserted, insertErr := c.InsertEvent(ctx, invite())
	updated, updateErr := c.UpdateEvent(ctx, eventID, invite())
	deleteErr := c.DeleteEvent(ctx, eventID)

	if busy != nil || inserted != nil || updated != nil ||
		errors.Join(busyErr, insertErr, updateErr, deleteErr) != nil || len(g.all()) != 0 {
		t.Fatalf("disconnected calls = %v %v %v, errors %v %v %v %v, %d requests; want nothing",
			busy, inserted, updated, busyErr, insertErr, updateErr, deleteErr, len(g.all()))
	}
}

func TestEveryCallReportsACredentialItCannotRead(t *testing.T) {
	t.Parallel()

	g := newGoogle(t)
	c, tx := newCalendar(t, g)
	connect(t, c)

	other := New(testConfig(g.server.URL), tx)
	other.sealer = newSealer("another-secret")
	ctx := t.Context()
	from, to := week()

	_, busyErr := other.Busy(ctx, from, to)
	_, insertErr := other.InsertEvent(ctx, invite())
	_, updateErr := other.UpdateEvent(ctx, eventID, invite())
	deleteErr := other.DeleteEvent(ctx, eventID)

	for _, err := range []error{busyErr, insertErr, updateErr, deleteErr} {
		if !errors.Is(err, ErrGoogle) {
			t.Errorf("call error = %v; want ErrGoogle: the slot page shows its notice, a booking POST 503 (.:V5, .:V6)", err)
		}
	}

	if len(g.all()) != 0 {
		t.Fatalf("%d requests to Google; want none", len(g.all()))
	}
}

func TestTheConnectedCallsReachGoogle(t *testing.T) {
	t.Parallel()

	g := newGoogle(t)
	c, _ := newCalendar(t, g)
	connect(t, c)

	ctx := t.Context()
	from, to := week()

	busy, busyErr := c.Busy(ctx, from, to)
	inserted, insertErr := c.InsertEvent(ctx, invite())
	updated, updateErr := c.UpdateEvent(ctx, eventID, invite())
	deleteErr := c.DeleteEvent(ctx, eventID)

	want := Event{ID: eventID, MeetURL: meetURL}
	if len(busy) != 5 || *inserted != want || *updated != want ||
		errors.Join(busyErr, insertErr, updateErr, deleteErr) != nil || len(g.all()) != 4 {
		t.Fatalf("connected calls = %d busy, %v, %v, errors %v; want the fixtures, 4 requests",
			len(busy), inserted, updated, errors.Join(busyErr, insertErr, updateErr, deleteErr))
	}
}

// go C4 query budget: a call reads the credential once.
func TestABusyCallReadsTheCredentialOnce(t *testing.T) {
	t.Parallel()

	g := newGoogle(t)
	pool, counter := testdb.Pool(t)

	tx, err := pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}

	t.Cleanup(func() { _ = tx.Rollback(context.Background()) })

	c := New(testConfig(g.server.URL), tx)
	connect(t, c)

	before := counter.Count()
	from, to := week()

	_, err = c.Busy(t.Context(), from, to)
	if err != nil || counter.Count()-before != 1 {
		t.Fatalf("Busy() = %v in %d queries; want 1", err, counter.Count()-before)
	}
}
