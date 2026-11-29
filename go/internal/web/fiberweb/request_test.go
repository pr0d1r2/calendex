package fiberweb

import (
	"bytes"
	"calendex/internal/web"
	"context"
	"io"
	"mime/multipart"
	"net"
	"net/http"
	"net/http/httptest"
	"net/http/httptrace"
	"net/url"
	"strings"
	"testing"

	"github.com/gofiber/fiber/v3"
)

// answered is what a test reads of a response besides its body.
type answered struct {
	StatusCode int
	Header     http.Header
}

// try runs req through app and answers its status, header and body.
func try(t *testing.T, app *fiber.App, req *http.Request) (answered, string) {
	t.Helper()

	resp, err := app.Test(req)
	if err != nil {
		t.Fatal(err)
	}

	body, _ := io.ReadAll(resp.Body)
	_ = resp.Body.Close()

	return answered{StatusCode: resp.StatusCode, Header: resp.Header}, string(body)
}

// echo answers what the handler read of the request, one field per read,
// as web's own NetRequest test does for chi.
func echo(req web.Request) web.Reply {
	return web.Text(http.StatusOK, strings.Join([]string{
		req.Method(), req.Path(), req.Host(), req.Param("id"), req.Query("q"), req.FormValue("f"),
		req.FormValue("only"), req.PostFormValue("p"), req.PostForm().Get("p"), req.Header("X-Probe"),
		req.Cookie("c"), req.Cookie("none"),
	}, "|"))
}

// echoPath is the route the request tests read through.
const echoPath = "/r/{id}"

func echoApp() *fiber.App {
	app := fiber.New(Config())
	mount(app, []web.Table{{Routes: []web.Route{
		{Method: http.MethodPost, Path: echoPath, Handle: echo},
		{Method: http.MethodGet, Path: echoPath, Handle: echo},
	}}})

	return app
}

func TestARequestReadsAsNetHTTPDoes(t *testing.T) {
	t.Parallel()

	body := url.Values{"f": {"body", "late"}, "p": {"posted"}}
	req := httptest.NewRequestWithContext(t.Context(), http.MethodPost,
		"http://example.test/r/7?q=one&q=two&f=query&only=q", strings.NewReader(body.Encode()))
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	req.Header.Set("X-Probe", "probe")
	req.AddCookie(&http.Cookie{Name: "c", Value: "cookie", Secure: true, HttpOnly: true, SameSite: http.SameSiteLaxMode})

	// The same reads as web's NetRequest test, plus FormValue from the query.
	want := "POST|/r/7|example.test|7|one|body|q|posted|posted|probe|cookie|"
	if _, got := try(t, echoApp(), req); got != want {
		t.Fatalf("reads = %q; want %q", got, want)
	}
}

func TestAGetsBodyIsNotReadAsForm(t *testing.T) {
	t.Parallel()

	req := httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/r/1?f=query", strings.NewReader("f=body&p=x"))
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")

	if _, got := try(t, echoApp(), req); !strings.HasPrefix(got, "GET|/r/1|example.com|1||query||||") {
		t.Fatalf("GET reads = %q; want the query only", got)
	}
}

func TestAMultipartBodyIsReadAsForm(t *testing.T) {
	t.Parallel()

	var body bytes.Buffer

	parts := multipart.NewWriter(&body)
	_ = parts.WriteField("p", "part")
	_ = parts.Close()

	req := httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/r/2", &body)
	req.Header.Set("Content-Type", parts.FormDataContentType())

	if _, got := try(t, echoApp(), req); !strings.Contains(got, "|part|part|") {
		t.Fatalf("multipart reads = %q; want p = part", got)
	}
}

func TestOneRequestIsReadOncePerCtx(t *testing.T) {
	t.Parallel()

	app := fiber.New(Config())
	app.Get("/", func(c fiber.Ctx) error {
		first, second := newRequest(c), newRequest(c)
		if first != second {
			return c.SendString("two")
		}

		return c.SendString("one")
	})

	if _, got := try(t, app, httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/", nil)); got != "one" {
		t.Fatalf("newRequest made %s requests for one ctx", got)
	}
}

// keeper is a handler that keeps every read of its requests past the
// request, as a goroutine or a cache would.
func keeper(kept chan<- []string) web.Handler {
	return func(req web.Request) web.Reply {
		kept <- []string{
			req.Method(), req.Path(), req.Host(), req.Param("id"), req.Query("q"), req.FormValue("f"),
			req.PostFormValue("p"), req.Header("X-Probe"), req.Cookie("c"),
		}

		return web.Text(http.StatusOK, "")
	}
}

// post sends a form request carrying v in every place a handler reads,
// and reports whether it reused a connection.
func post(t *testing.T, client *http.Client, base, v string) bool {
	t.Helper()

	reused := false
	trace := &httptrace.ClientTrace{GotConn: func(info httptrace.GotConnInfo) { reused = info.Reused }}
	req, _ := http.NewRequestWithContext(httptrace.WithClientTrace(t.Context(), trace), http.MethodPost,
		base+"/r/"+v+"?q="+v, strings.NewReader(url.Values{"f": {v}, "p": {v}}.Encode()))
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	req.Header.Set("X-Probe", v)
	req.Header.Set("Cookie", "c="+v)

	resp, err := client.Do(req)
	if err != nil {
		t.Fatal(err)
	}

	_, _ = io.Copy(io.Discard, resp.Body)
	_ = resp.Body.Close()

	return reused
}

// fasthttp reuses a connection's ctx and buffers once a handler returns,
// so every string a handler reads must be its own copy: request A's
// reads, kept past A, stay as they were when request B arrives on the
// same connection (bench/parity.md, pooled request context).
func TestReadsKeptPastARequestSurviveTheNextOnItsConnection(t *testing.T) {
	t.Parallel()

	kept := make(chan []string, 2)
	app := fiber.New(Config())
	mount(app, []web.Table{{Routes: []web.Route{{Method: http.MethodPost, Path: echoPath, Handle: keeper(kept)}}}})

	base := serving(t, app)
	client := &http.Client{Transport: &http.Transport{MaxConnsPerHost: 1}}

	post(t, client, base, "aaaaaaaa")

	if !post(t, client, base, "bbbbbbbb") {
		t.Fatal("request B came on a new connection; the test needs it on A's")
	}

	a, host := strings.Join(<-kept, "|"), strings.TrimPrefix(base, "http://")
	if want := "POST|/r/aaaaaaaa|" + host + strings.Repeat("|aaaaaaaa", 6); a != want {
		t.Fatalf("request A's reads after B = %q; want %q", a, want)
	}
}

// serving serves app on a local port until the test ends: its base URL.
func serving(t *testing.T, app *fiber.App) string {
	t.Helper()

	listener, err := (&net.ListenConfig{}).Listen(t.Context(), "tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}

	srv := Server{App: app}

	go func() { _ = srv.Serve(listener) }()

	t.Cleanup(func() { _ = srv.Shutdown(context.Background()) })

	return "http://" + listener.Addr().String()
}

func TestWriteSendsWhatTheReplyResolvesTo(t *testing.T) {
	t.Parallel()

	app := fiber.New(Config())
	app.Get("/", handle(func(web.Request) web.Reply { return web.Redirect(http.StatusFound, "/there") }))

	resp, body := try(t, app, httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/", nil))

	// The same bytes as net/http's own http.Redirect.
	own := httptest.NewRecorder()
	http.Redirect(own, httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/", nil), "/there", http.StatusFound)

	if resp.StatusCode != http.StatusFound || resp.Header.Get("Location") != "/there" || body != own.Body.String() ||
		resp.Header.Get("Content-Type") != own.Header().Get("Content-Type") {
		t.Fatalf("redirect = %d %v %q; want http.Redirect's %q", resp.StatusCode, resp.Header, body, own.Body.String())
	}
}
