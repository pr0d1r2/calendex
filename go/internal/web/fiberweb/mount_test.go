package fiberweb

import (
	"calendex/internal/web"
	"context"
	"net/http"
	"net/http/httptest"
	"net/url"
	"slices"
	"strings"
	"testing"

	"github.com/gofiber/fiber/v3"
)

func answer(status int) web.Handler {
	return func(web.Request) web.Reply { return web.Text(status, "") }
}

func TestFiberPathReadsChisPatterns(t *testing.T) {
	t.Parallel()

	for pattern, want := range map[string]string{
		"/":                         "/",
		"/b/{key}/cancel":           "/b/:key/cancel",
		"/{slug:[a-z0-9-]+}/x/{id}": "/:slug<regex(^[a-z0-9-]+$)>/x/:id",
	} {
		if got := fiberPath(pattern); got != want {
			t.Errorf("fiberPath(%q) = %q; want %q", pattern, got, want)
		}
	}
}

func TestRoutesPutStaticPathsBeforeParameters(t *testing.T) {
	t.Parallel()

	got := routes([]web.Table{
		{Routes: []web.Route{{Method: http.MethodGet, Path: "/{slug}", Handle: answer(1)}}},
		{Prefix: "/admin/x", Routes: []web.Route{
			{Method: http.MethodGet, Path: "/", Handle: answer(1)},
			{Method: http.MethodGet, Path: "/{id}/edit", Handle: answer(1)},
		}},
	})

	paths := make([]string, 0, len(got))
	for _, r := range got {
		paths = append(paths, r.path)
	}

	if want := []string{"/admin/x", "/admin/x/", "/:slug", "/admin/x/:id/edit"}; !slices.Equal(paths, want) {
		t.Fatalf("routes() = %v; want %v", paths, want)
	}
}

// chi's routing, which Config and mount keep (go V5): a static path wins
// over a parameter, a constrained parameter refuses what its pattern
// does not match, case and the trailing slash count.
func TestMountRoutesAsChiDoes(t *testing.T) {
	t.Parallel()

	app := fiber.New(Config())
	mount(app, []web.Table{
		{Routes: []web.Route{
			{Method: http.MethodGet, Path: "/{slug:[a-z0-9-]+}", Handle: answer(http.StatusAccepted)},
		}},
		{Routes: []web.Route{{Method: http.MethodGet, Path: "/login", Handle: answer(http.StatusOK)}}},
	})

	for path, want := range map[string]int{
		"/login": http.StatusOK, "/intro-30": http.StatusAccepted, "/Intro-30": http.StatusNotFound,
		"/login/": http.StatusNotFound, "/a/b": http.StatusNotFound,
	} {
		resp, _ := try(t, app, httptest.NewRequestWithContext(t.Context(), http.MethodGet, path, nil))
		if resp.StatusCode != want {
			t.Errorf("GET %s = %d; want %d", path, resp.StatusCode, want)
		}
	}
}

func TestAnOverrideTableRoutesAPostByItsMethodField(t *testing.T) {
	t.Parallel()

	app := fiber.New(Config())
	mount(app, []web.Table{{Prefix: "/x", Override: true, Routes: []web.Route{
		{Method: http.MethodGet, Path: "/", Handle: answer(http.StatusOK)},
		{Method: http.MethodPost, Path: "/", Handle: answer(http.StatusCreated)},
		{Method: http.MethodDelete, Path: "/{id}", Handle: answer(http.StatusNoContent)},
	}}})

	for _, c := range []struct {
		method, path, field string
		want                int
	}{
		{http.MethodGet, "/x", "", http.StatusOK},
		{http.MethodGet, "/x/", "", http.StatusOK},
		{http.MethodPost, "/x", "", http.StatusCreated},
		{http.MethodPost, "/x/1", "DELETE", http.StatusNoContent},
		{http.MethodPost, "/x/1", "", http.StatusMethodNotAllowed},
	} {
		req := httptest.NewRequestWithContext(t.Context(), c.method, c.path,
			strings.NewReader(url.Values{web.MethodField: {c.field}}.Encode()))
		req.Header.Set("Content-Type", "application/x-www-form-urlencoded")

		if resp, _ := try(t, app, req); resp.StatusCode != c.want {
			t.Errorf("%s %s _method=%q = %d; want %d", c.method, c.path, c.field, resp.StatusCode, c.want)
		}
	}
}

type ctxKey struct{}

// sessionCookie is the Set-Cookie the test gate hands back.
const sessionCookie = "s=1; Path=/"

// The gate's pass: its context reaches the handler, its refusal answers
// instead, and its cookie goes out with any response, a 404 too.
func TestTheGateRunsBeforeRouting(t *testing.T) {
	t.Parallel()

	gated := func(req web.Request) web.Pass {
		pass := web.Pass{
			Context: context.WithValue(req.Context(), ctxKey{}, "seen"),
			Cookie:  func() string { return sessionCookie },
		}

		if req.Header("X-Refuse") != "" {
			refusal := web.Error(http.StatusForbidden, "no")
			pass.Refusal = &refusal
		}

		return pass
	}

	seen := func(req web.Request) web.Reply {
		value, _ := req.Context().Value(ctxKey{}).(string)

		return web.Text(http.StatusOK, value)
	}
	app := fiber.New(Config())
	app.Use(gate(gated))
	mount(app, []web.Table{{Routes: []web.Route{{Method: http.MethodGet, Path: "/", Handle: seen}}}})

	resp, body := try(t, app, httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/", nil))
	if body != "seen" || resp.Header.Get("Set-Cookie") != sessionCookie {
		t.Fatalf("GET / = %q, cookie %q; want the gate's context and cookie", body, resp.Header.Get("Set-Cookie"))
	}

	refused := httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/", nil)
	refused.Header.Set("X-Refuse", "1")

	if resp, body := try(t, app, refused); resp.StatusCode != http.StatusForbidden || body != "no\n" {
		t.Fatalf("refused GET / = %d %q; want 403 no", resp.StatusCode, body)
	}

	resp, _ = try(t, app, httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/none", nil))
	if resp.StatusCode != http.StatusNotFound || resp.Header.Get("Set-Cookie") != sessionCookie {
		t.Fatalf("GET /none = %d, cookie %q; want 404 with the cookie", resp.StatusCode, resp.Header.Get("Set-Cookie"))
	}

	silent := func(req web.Request) web.Pass {
		return web.Pass{Context: req.Context(), Cookie: func() string { return "" }}
	}
	quiet := fiber.New(Config())
	quiet.Use(gate(silent))

	if resp, _ := try(t, quiet, httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/", nil)); len(
		resp.Header.Values("Set-Cookie")) != 0 {
		t.Fatalf("an unchanged session sent %v", resp.Header.Values("Set-Cookie"))
	}
}
