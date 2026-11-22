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
	t.Setenv("DATABASE_URL", "postgres://%zz")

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
		done <- run(ctx, env(map[string]string{"DATABASE_URL": testdb.URL(t), "PORT": port}), &bytes.Buffer{})
	}()

	// The shell routes nothing yet: a 404 proves the server answers.
	url := "http://127.0.0.1:" + port + "/"
	deadline := time.Now().Add(5 * time.Second)

	for !served(ctx, url, http.StatusNotFound) {
		if time.Now().After(deadline) {
			t.Fatalf("%s never answered", url)
		}

		time.Sleep(20 * time.Millisecond)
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

	status := run(context.Background(), env(map[string]string{"PORT": "not-a-port"}), &stderr)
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
