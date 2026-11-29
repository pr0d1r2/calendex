package app

import (
	"bytes"
	"calendex/internal/testdb"
	"calendex/internal/web"
	"context"
	"net"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riverqueue/river"
)

// databaseURL is the variable naming the database Run connects to.
const databaseURL = "DATABASE_URL"

// portVar is the variable naming the port Run listens on.
const portVar = "PORT"

// envVar names the environment; "production" requires the secret.
const envVar = "CALENDEX_ENV"

// secretVar is the secret key's variable.
const secretVar = "CALENDEX_SECRET_KEY" //nolint:gosec // the variable's name, not a secret.

// badDatabaseURL does not parse, so Run stops at the database.
const badDatabaseURL = "postgres://%zz"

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

// plain is a web stack for these tests: net/http over the shell router
// with every node's table and auth's gate.
//
//nolint:ireturn // a Stack, which Run serves.
func plain(pool *pgxpool.Pool, n Nodes) Server {
	return &http.Server{ReadHeaderTimeout: time.Second, Handler: web.NewRouter(web.Deps{
		DB: pool, Middleware: []func(http.Handler) http.Handler{n.SignIn.Middleware}, Tables: n.Tables(),
	})}
}

func status(ctx context.Context, url string) int {
	req, _ := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)

	client := &http.Client{CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}

	resp, err := client.Do(req)
	if err != nil {
		return 0
	}

	_ = resp.Body.Close()

	return resp.StatusCode
}

func TestRunServesTheStackUntilCancelled(t *testing.T) {
	t.Parallel()

	port := freePort(t)
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan int, 1)

	go func() {
		done <- Run(ctx, env(map[string]string{databaseURL: testdb.URL(t), portVar: port}), &bytes.Buffer{}, plain)
	}()

	base := "http://127.0.0.1:" + port
	deadline := time.Now().Add(5 * time.Second)

	for status(ctx, base+"/up") != http.StatusOK {
		if time.Now().After(deadline) {
			t.Fatalf("%s/up never answered 200", base)
		}

		time.Sleep(20 * time.Millisecond)
	}

	// Every node's table is mounted: auth, availability, calendar, booking.
	for path, want := range map[string]int{
		"/login": http.StatusOK, "/admin/event_types": http.StatusSeeOther,
		"/oauth/callback": http.StatusSeeOther, "/no-such-slug": http.StatusNotFound,
	} {
		if got := status(ctx, base+path); got != want {
			t.Errorf("GET %s = %d; want %d", path, got, want)
		}
	}

	cancel()

	if code := <-done; code != 0 {
		t.Fatalf("Run() = %d after cancel; want 0", code)
	}
}

func TestRunReportsABadDatabaseURL(t *testing.T) {
	t.Parallel()

	var stderr bytes.Buffer

	code := Run(context.Background(), env(map[string]string{databaseURL: badDatabaseURL}), &stderr, plain)
	if code != 1 || !strings.Contains(stderr.String(), "calendex: database:") {
		t.Fatalf("Run() = %d, %q; want 1 and a database error", code, stderr.String())
	}
}

func TestRunReportsAListenError(t *testing.T) {
	t.Parallel()

	var stderr bytes.Buffer

	code := Run(context.Background(), env(map[string]string{portVar: "not-a-port"}), &stderr, plain)
	if code != 1 || !strings.Contains(stderr.String(), "calendex: listen:") {
		t.Fatalf("Run() = %d, %q; want 1 and a listen error", code, stderr.String())
	}
}

func TestRunReportsABadQueueConfig(t *testing.T) {
	saved := queues
	queues = map[string]river.QueueConfig{"broken": {MaxWorkers: 0}}

	t.Cleanup(func() { queues = saved })

	var stderr bytes.Buffer

	code := Run(context.Background(), env(map[string]string{}), &stderr, plain)
	if code != 1 || !strings.Contains(stderr.String(), "calendex: jobs:") {
		t.Fatalf("Run() = %d, %q; want 1 and a jobs error", code, stderr.String())
	}
}

func TestRunReportsABadSMTPURL(t *testing.T) {
	t.Parallel()

	var stderr bytes.Buffer

	code := Run(context.Background(), env(map[string]string{"SMTP_URL": "smtp://"}), &stderr, plain)
	if code != 1 || !strings.Contains(stderr.String(), "calendex: mail:") {
		t.Fatalf("Run() = %d, %q; want 1 and a mail error", code, stderr.String())
	}
}

func TestRunReportsJobsThatCannotStart(t *testing.T) {
	t.Parallel()

	var stderr bytes.Buffer

	code := Run(context.Background(), env(map[string]string{
		databaseURL: "postgres://postgres@127.0.0.1:1/none?connect_timeout=1", portVar: freePort(t),
	}), &stderr, plain)
	if code != 1 || !strings.Contains(stderr.String(), "calendex: jobs:") {
		t.Fatalf("Run() = %d, %q; want 1 and a jobs error", code, stderr.String())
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

	code := Run(context.Background(), env(map[string]string{databaseURL: testdb.URL(t)}), &stderr, plain)
	if code != 1 || !strings.Contains(stderr.String(), "calendex: serve:") {
		t.Fatalf("Run() = %d, %q; want 1 and a serve error", code, stderr.String())
	}
}

func TestRunReportsAnUnknownTimeZone(t *testing.T) {
	t.Parallel()

	var stderr bytes.Buffer

	code := Run(context.Background(), env(map[string]string{"CALENDEX_TIME_ZONE": "Mars/Olympus"}), &stderr, plain)
	if code != 1 || !strings.Contains(stderr.String(), "calendex: availability: time zone:") {
		t.Fatalf("Run() = %d, %q; want 1 and a time zone error", code, stderr.String())
	}
}

// .:V11: in production a missing CALENDEX_SECRET_KEY stops the boot
// before anything connects, as RAILS_ENV=production and MIX_ENV=prod do.
func TestRunRefusesProductionWithoutASecret(t *testing.T) {
	t.Parallel()

	var stderr bytes.Buffer

	code := Run(context.Background(), env(map[string]string{
		envVar: production, databaseURL: badDatabaseURL,
	}), &stderr, plain)
	if code != 1 || !strings.Contains(stderr.String(), "calendex: CALENDEX_SECRET_KEY is required") {
		t.Fatalf("Run() = %d, %q; want 1 and the secret refused", code, stderr.String())
	}
}

// With the secret set, or outside production, the boot goes on: here as
// far as the database error.
func TestRunBootsWithASecretOrOutsideProduction(t *testing.T) {
	t.Parallel()

	for name, values := range map[string]map[string]string{
		"production with a secret":   {envVar: production, secretVar: strings.Repeat("k", 32)},
		"development without secret": {envVar: "development"},
		"test, a short secret":       {envVar: "test", secretVar: "k"},
		"no CALENDEX_ENV":            {},
	} {
		values[databaseURL] = badDatabaseURL

		var stderr bytes.Buffer

		code := Run(context.Background(), env(values), &stderr, plain)
		if code != 1 || !strings.Contains(stderr.String(), "calendex: database:") {
			t.Errorf("Run(%s) = %d, %q; want the boot to reach the database", name, code, stderr.String())
		}
	}
}

// .:V11: a CALENDEX_ENV the build does not know, a typo of production
// above all, stops the boot rather than running as development; in
// production a secret under 32 bytes is refused too.
func TestRunRefusesAnUnknownEnvironmentAndAShortProductionSecret(t *testing.T) {
	t.Parallel()

	for want, values := range map[string]map[string]string{
		"calendex: CALENDEX_ENV must be": {envVar: "Production"},
		"calendex: CALENDEX_SECRET_KEY must be at least 32 bytes": {
			envVar: production, secretVar: strings.Repeat("k", 31),
		},
	} {
		values[databaseURL] = badDatabaseURL

		var stderr bytes.Buffer

		code := Run(context.Background(), env(values), &stderr, plain)
		if code != 1 || !strings.Contains(stderr.String(), want) {
			t.Errorf("Run(%v) = %d, %q; want %q", values, code, stderr.String(), want)
		}
	}
}

func TestTablesHoldEveryNodesRoutes(t *testing.T) {
	t.Parallel()

	pool, _ := testdb.Pool(t)

	n, err := Wire(pool, env(map[string]string{}))
	if err != nil {
		t.Fatal(err)
	}

	paths := map[string]bool{}

	for _, table := range n.Tables() {
		for _, route := range table.Routes {
			paths[table.Prefix+route.Path] = true
		}
	}

	for _, want := range []string{
		"/login", "/admin/event_types/", "/admin/availability/", "/admin/overrides/",
		"/admin/calendar", "/b/{token}", "/",
	} {
		if !paths[want] {
			t.Errorf("Tables() has no %s; got %v", want, paths)
		}
	}
}
