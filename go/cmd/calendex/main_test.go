package main

import (
	"bytes"
	"calendex/internal/testdb"
	"context"
	"net"
	"net/http"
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
