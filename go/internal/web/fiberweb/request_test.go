package fiberweb

import (
	"bytes"
	"calendex/internal/web"
	"io"
	"mime/multipart"
	"net/http"
	"net/http/httptest"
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

func echoApp() *fiber.App {
	app := fiber.New(Config())
	mount(app, []web.Table{{Routes: []web.Route{
		{Method: http.MethodPost, Path: "/r/{id}", Handle: echo},
		{Method: http.MethodGet, Path: "/r/{id}", Handle: echo},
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
