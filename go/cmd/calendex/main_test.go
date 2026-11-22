package main

import (
	"bytes"
	"calendex/internal/testdb"
	"context"
	"html"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"regexp"
	"strings"
	"testing"
	"time"

	"github.com/riverqueue/river"
)

// databaseURL is the variable naming the database run connects to.
const databaseURL = "DATABASE_URL"

// portVar is the variable naming the port run listens on.
const portVar = "PORT"

func env(values map[string]string) func(string) string {
	return func(key string) string { return values[key] }
}

func freePort(t *testing.T) string {
	t.Helper()

	listener, err := (&net.ListenConfig{}).Listen(context.Background(), "tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}

	defer func() { _ = listener.Close() }()

	_, port, _ := net.SplitHostPort(listener.Addr().String())

	return port
}

func TestMainExitsWithRunsStatus(t *testing.T) {
	t.Setenv(databaseURL, "postgres://%zz")

	var status int

	saved := exit
	exit = func(code int) { status = code }

	t.Cleanup(func() { exit = saved })
	main()

	if status != 1 {
		t.Fatalf("main() exit status = %d; want 1 for a bad DATABASE_URL", status)
	}
}

func TestRunServesUntilCancelled(t *testing.T) {
	t.Parallel()

	port := freePort(t)
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan int, 1)

	go func() {
		done <- run(ctx, env(map[string]string{databaseURL: testdb.URL(t), portVar: port}), &bytes.Buffer{})
	}()

	url := "http://127.0.0.1:" + port + "/up"
	deadline := time.Now().Add(5 * time.Second)

	for !served(ctx, url, http.StatusOK) {
		if time.Now().After(deadline) {
			t.Fatalf("%s never answered 200", url)
		}

		time.Sleep(20 * time.Millisecond)
	}

	// The calendar node is mounted: its owner-only callback sends a
	// visitor without the session to /login (calendar §I, .:V11).
	if !served(ctx, "http://127.0.0.1:"+port+"/oauth/callback", http.StatusOK) {
		t.Fatal("GET /oauth/callback did not reach /login; is the calendar node mounted?")
	}

	// The booking node is mounted: / lists event types, an unknown slug
	// is its 404 page (root §I).
	if !served(ctx, "http://127.0.0.1:"+port+"/", http.StatusOK) ||
		!served(ctx, "http://127.0.0.1:"+port+"/no-such-slug", http.StatusNotFound) {
		t.Fatal("GET / or /no-such-slug did not reach booking; is the booking node mounted?")
	}

	cancel()

	if status := <-done; status != 0 {
		t.Fatalf("run() = %d after cancel; want 0", status)
	}
}

func served(ctx context.Context, url string, want int) bool {
	req, _ := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)

	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		return false
	}

	_ = resp.Body.Close()

	return resp.StatusCode == want
}

func TestRunReportsAListenError(t *testing.T) {
	t.Parallel()

	var stderr bytes.Buffer

	status := run(context.Background(), env(map[string]string{portVar: "not-a-port"}), &stderr)
	if status != 1 || !strings.Contains(stderr.String(), "calendex: listen:") {
		t.Fatalf("run() = %d, %q; want 1 and a listen error", status, stderr.String())
	}
}

func TestRunReportsABadQueueConfig(t *testing.T) {
	saved := queues
	queues = map[string]river.QueueConfig{"broken": {MaxWorkers: 0}}

	t.Cleanup(func() { queues = saved })

	var stderr bytes.Buffer

	status := run(context.Background(), env(map[string]string{}), &stderr)
	if status != 1 || !strings.Contains(stderr.String(), "calendex: jobs:") {
		t.Fatalf("run() = %d, %q; want 1 and a jobs error", status, stderr.String())
	}
}

func TestRunReportsABadSMTPURL(t *testing.T) {
	t.Parallel()

	var stderr bytes.Buffer

	status := run(context.Background(), env(map[string]string{"SMTP_URL": "smtp://"}), &stderr)
	if status != 1 || !strings.Contains(stderr.String(), "calendex: mail:") {
		t.Fatalf("run() = %d, %q; want 1 and a mail error", status, stderr.String())
	}
}

func TestRunReportsJobsThatCannotStart(t *testing.T) {
	t.Parallel()

	var stderr bytes.Buffer

	status := run(context.Background(), env(map[string]string{
		databaseURL: "postgres://postgres@127.0.0.1:1/none?connect_timeout=1", portVar: freePort(t),
	}), &stderr)
	if status != 1 || !strings.Contains(stderr.String(), "calendex: jobs:") {
		t.Fatalf("run() = %d, %q; want 1 and a jobs error", status, stderr.String())
	}
}

// failingListener accepts nothing: Serve returns its first Accept error.
type failingListener struct{ net.Listener }

func (failingListener) Accept() (net.Conn, error) { return nil, net.ErrClosed }

func TestRunReportsAServeError(t *testing.T) {
	saved := listen
	listen = func(ctx context.Context, network, _ string) (net.Listener, error) {
		listener, err := saved(ctx, network, "127.0.0.1:0")

		return failingListener{listener}, err
	}

	t.Cleanup(func() { listen = saved })

	var stderr bytes.Buffer

	status := run(context.Background(), env(map[string]string{databaseURL: testdb.URL(t)}), &stderr)
	if status != 1 || !strings.Contains(stderr.String(), "calendex: serve:") {
		t.Fatalf("run() = %d, %q; want 1 and a serve error", status, stderr.String())
	}
}

func TestRunReportsAnUnknownTimeZone(t *testing.T) {
	t.Parallel()

	var stderr bytes.Buffer

	status := run(context.Background(), env(map[string]string{"CALENDEX_TIME_ZONE": "Mars/Olympus"}), &stderr)
	if status != 1 || !strings.Contains(stderr.String(), "calendex: availability: time zone:") {
		t.Fatalf("run() = %d, %q; want 1 and a time zone error", status, stderr.String())
	}
}

func TestRunServesTheAvailabilityPagesBehindTheGuard(t *testing.T) {
	t.Parallel()

	port := freePort(t)
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan int, 1)

	go func() {
		done <- run(ctx, env(map[string]string{databaseURL: testdb.URL(t), portVar: port}), &bytes.Buffer{})
	}()

	base := "http://127.0.0.1:" + port
	deadline := time.Now().Add(5 * time.Second)

	for !served(ctx, base+"/up", http.StatusOK) {
		if time.Now().After(deadline) {
			t.Fatalf("%s/up never answered 200", base)
		}

		time.Sleep(20 * time.Millisecond)
	}

	client := &http.Client{CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}

	for _, path := range []string{"/admin/event_types", "/admin/availability", "/admin/overrides"} {
		req, _ := http.NewRequestWithContext(ctx, http.MethodGet, base+path, nil)

		resp, err := client.Do(req)
		if err != nil {
			t.Fatal(err)
		}

		_ = resp.Body.Close()

		if resp.StatusCode != http.StatusSeeOther || resp.Header.Get("Location") != "/login" {
			t.Errorf("GET %s = %d → %q; want 303 /login", path, resp.StatusCode, resp.Header.Get("Location"))
		}
	}

	cancel()

	if status := <-done; status != 0 {
		t.Fatalf("run() = %d after cancel; want 0", status)
	}
}

// csrfMeta finds the CSRF token a page carries (auth §I).
var csrfMeta = regexp.MustCompile(`<meta name="csrf-token" content="([^"]+)">`)

// nextMonday is 10:00 in Warsaw on the Monday at least a week ahead: a
// free slot more than 24 h away.
func nextMonday(t *testing.T) time.Time {
	t.Helper()

	warsaw, err := time.LoadLocation("Europe/Warsaw")
	if err != nil {
		t.Fatal(err)
	}

	day := time.Now().In(warsaw).AddDate(0, 0, 7)
	for day.Weekday() != time.Monday {
		day = day.AddDate(0, 0, 1)
	}

	return time.Date(day.Year(), day.Month(), day.Day(), 10, 0, 0, 0, warsaw)
}

func TestWireQueuesTheReminderWhenABookingCommits(t *testing.T) {
	t.Parallel()

	pool, _ := testdb.Pool(t)
	ctx := t.Context()
	clean := func() {
		for _, sql := range []string{
			`DELETE FROM river_job WHERE kind IN ('reminder', 'booking_notice')`,
			`DELETE FROM bookings`, `DELETE FROM event_types WHERE slug = 'reminder-wiring'`,
			`DELETE FROM availability_rules WHERE weekday = 1 AND start_time = '09:00'`,
		} {
			_, _ = pool.Exec(context.Background(), sql)
		}
	}

	clean()
	t.Cleanup(clean)

	_, err := pool.Exec(ctx, `INSERT INTO event_types (slug, name, duration_min, created_at, updated_at)
		VALUES ('reminder-wiring', 'Reminder wiring', 30, now(), now())`)
	if err == nil {
		_, err = pool.Exec(ctx, `INSERT INTO availability_rules (weekday, start_time, end_time, created_at, updated_at)
			VALUES (1, '09:00', '17:00', now(), now())`)
	}

	if err != nil {
		t.Fatal(err)
	}

	built, err := wire(pool, env(map[string]string{}))
	if err != nil {
		t.Fatal(err)
	}

	handler := router(pool, built)

	// The booker's session and its CSRF token, as a browser gets them.
	page := httptest.NewRecorder()
	handler.ServeHTTP(page, httptest.NewRequestWithContext(ctx, http.MethodGet, "/", nil))

	token := csrfMeta.FindStringSubmatch(page.Body.String())
	if token == nil {
		t.Fatalf("GET / = %d without a CSRF token", page.Code)
	}

	start := nextMonday(t)
	form := url.Values{
		"start_at": {start.Format(time.RFC3339)}, "tz": {"Europe/Warsaw"}, "name": {"Ada Lovelace"},
		"email": {"ada@example.com"}, "authenticity_token": {html.UnescapeString(token[1])},
	}
	req := httptest.NewRequestWithContext(ctx, http.MethodPost, "/reminder-wiring/bookings",
		strings.NewReader(form.Encode()))
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")

	for _, cookie := range page.Result().Cookies() {
		req.AddCookie(cookie)
	}

	resp := httptest.NewRecorder()
	handler.ServeHTTP(resp, req)

	var at time.Time

	err = pool.QueryRow(ctx, `SELECT scheduled_at FROM river_job WHERE kind = 'reminder'`).Scan(&at)
	if resp.Code != http.StatusSeeOther || err != nil || !at.Equal(start.Add(-24*time.Hour)) {
		t.Fatalf("POST = %d %q; reminder at %v (%v); want 303 and one at start - 24 h (.:V8)",
			resp.Code, resp.Body.String(), at, err)
	}
}
