package fiberweb

import (
	"calendex/internal/testdb"
	"calendex/internal/web"
	"context"
	"errors"
	"net"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/gofiber/fiber/v3"
	"github.com/jackc/pgx/v5/pgxpool"
)

func get(t *testing.T, app *fiber.App, method, path string) (answered, string) {
	t.Helper()

	return try(t, app, httptest.NewRequestWithContext(t.Context(), method, path, nil))
}

func TestNewServesUpAgainstTheDatabase(t *testing.T) {
	t.Parallel()

	pool, queries := testdb.Pool(t)

	resp, body := get(t, New(Deps{DB: pool}), http.MethodGet, "/up")
	if resp.StatusCode != http.StatusOK || body != "ok\n" || queries.Count() != 1 {
		t.Fatalf("GET /up = %d %q in %d queries; want 200 ok in 1", resp.StatusCode, body, queries.Count())
	}

	down, err := pgxpool.New(t.Context(), "postgres://postgres@127.0.0.1:1/none")
	if err != nil {
		t.Fatal(err)
	}

	t.Cleanup(down.Close)

	if resp, _ := get(t, New(Deps{DB: down}), http.MethodGet, "/up"); resp.StatusCode != http.StatusServiceUnavailable {
		t.Fatalf("GET /up with no database = %d; want 503", resp.StatusCode)
	}
}

func TestNewServesTheVendoredHtmxOnly(t *testing.T) {
	t.Parallel()

	app := New(Deps{})

	resp, body := get(t, app, http.MethodGet, "/static/htmx.min.js")
	if resp.StatusCode != http.StatusOK || !strings.HasPrefix(body, "var htmx=") ||
		resp.Header.Get("Content-Type") != "text/javascript; charset=utf-8" {
		t.Fatalf("GET /static/htmx.min.js = %d %q %.20q", resp.StatusCode, resp.Header.Get("Content-Type"), body)
	}

	if resp, _ := get(t, app, http.MethodGet, "/static/README.md"); resp.StatusCode != http.StatusNotFound {
		t.Fatalf("GET /static/README.md = %d; want 404, the note is not served", resp.StatusCode)
	}
}

// chi's own answers off its routes: net/http's 404 text, an empty 405
// naming what the path allows, HEAD not answered by a GET route.
func TestTheRoutersRefusalsAreChis(t *testing.T) {
	t.Parallel()

	app := New(Deps{Tables: []web.Table{{Routes: []web.Route{
		{Method: http.MethodGet, Path: "/page", Handle: answer(http.StatusOK)},
	}}}})

	resp, body := get(t, app, http.MethodGet, "/none")
	if resp.StatusCode != http.StatusNotFound || body != "404 page not found\n" ||
		resp.Header.Get("X-Content-Type-Options") != "nosniff" {
		t.Fatalf("GET /none = %d %q; want net/http's 404", resp.StatusCode, body)
	}

	for _, method := range []string{http.MethodPost, http.MethodHead} {
		resp, body := get(t, app, method, "/page")
		if resp.StatusCode != http.StatusMethodNotAllowed || body != "" || resp.Header.Get("Content-Type") != "" ||
			resp.Header.Get("Allow") != http.MethodGet {
			t.Errorf("%s /page = %d %q %v; want an empty 405 allowing GET", method, resp.StatusCode, body, resp.Header)
		}
	}
}

func TestNewPutsTheGateBeforeEveryRoute(t *testing.T) {
	t.Parallel()

	refuse := func(req web.Request) web.Pass {
		refusal := web.Error(http.StatusForbidden, "gated")

		return web.Pass{Context: req.Context(), Refusal: &refusal, Cookie: func() string { return "" }}
	}

	resp, body := get(t, New(Deps{Gate: refuse}), http.MethodGet, "/up")
	if resp.StatusCode != http.StatusForbidden || body != "gated\n" {
		t.Fatalf("GET /up behind a refusing gate = %d %q; want 403", resp.StatusCode, body)
	}
}

var errBroken = errors.New("broken")

func TestAnyOtherErrorIsItsStatusText(t *testing.T) {
	t.Parallel()

	app := New(Deps{})
	app.Get("/broken", func(fiber.Ctx) error { return errBroken })
	app.Get("/large", func(fiber.Ctx) error { return fiber.ErrRequestEntityTooLarge })
	app.Get("/panic", func(fiber.Ctx) error { panic("boom") })

	for path, want := range map[string]int{
		"/broken": http.StatusInternalServerError, "/large": http.StatusRequestEntityTooLarge,
		"/panic": http.StatusInternalServerError,
	} {
		resp, body := get(t, app, http.MethodGet, path)
		if resp.StatusCode != want || body != http.StatusText(want)+"\n" {
			t.Errorf("GET %s = %d %q; want %d", path, resp.StatusCode, body, want)
		}
	}
}

func TestServerServesUntilShutDown(t *testing.T) {
	t.Parallel()

	listener, err := (&net.ListenConfig{}).Listen(t.Context(), "tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}

	srv := Server{App: New(Deps{})}
	served := make(chan error, 1)

	go func() { served <- srv.Serve(listener) }()

	url := "http://" + listener.Addr().String() + "/static/htmx.min.js"
	deadline := time.Now().Add(5 * time.Second)

	for {
		req, _ := http.NewRequestWithContext(t.Context(), http.MethodGet, url, nil)

		resp, err := http.DefaultClient.Do(req)
		if err == nil {
			_ = resp.Body.Close()

			break
		}

		if time.Now().After(deadline) {
			t.Fatalf("%s never answered: %v", url, err)
		}

		time.Sleep(10 * time.Millisecond)
	}

	err = srv.Shutdown(context.Background())
	if err != nil {
		t.Fatal(err)
	}

	err = <-served
	if err != nil {
		t.Fatalf("Serve() = %v after Shutdown; want nil", err)
	}
}
