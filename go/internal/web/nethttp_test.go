package web_test

import (
	"calendex/internal/web"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"
)

// echo answers what the handler read of the request, one line per read.
func echo(req web.Request) web.Reply {
	return web.Text(http.StatusOK, strings.Join([]string{
		req.Method(), req.Path(), req.Host(), req.Param("id"), req.Query("q"), req.FormValue("f"),
		req.PostFormValue("p"), req.PostForm().Get("p"), req.Header("X-Probe"), req.Cookie("c"), req.Cookie("none"),
	}, "|"))
}

func TestNetRequestReadsAsNetHTTPDoes(t *testing.T) {
	t.Parallel()

	router := web.NewRouter(web.Deps{Tables: []web.Table{{Routes: []web.Route{
		{Method: http.MethodPost, Path: "/r/{id}", Handle: echo},
	}}}})

	body := url.Values{"f": {"body", "late"}, "p": {"posted"}}
	req := httptest.NewRequestWithContext(t.Context(), http.MethodPost, "http://example.test/r/7?q=one&q=two&f=query",
		strings.NewReader(body.Encode()))
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	req.Header.Set("X-Probe", "probe")
	req.AddCookie(&http.Cookie{Name: "c", Value: "cookie", Secure: true, HttpOnly: true, SameSite: http.SameSiteLaxMode})

	rec := httptest.NewRecorder()
	router.ServeHTTP(rec, req)

	want := "POST|/r/7|example.test|7|one|body|posted|posted|probe|cookie|"
	if rec.Body.String() != want {
		t.Fatalf("reads = %q; want %q", rec.Body.String(), want)
	}
}

// A prefixed table with Override routes a form's POST by its _method,
// and its "/" is the prefix with or without the slash, as chi's Route.
func TestAPrefixedTableReadsTheMethodFieldBeforeRouting(t *testing.T) {
	t.Parallel()

	answer := func(status int) web.Handler {
		return func(web.Request) web.Reply { return web.Text(status, "") }
	}
	router := web.NewRouter(web.Deps{Tables: []web.Table{{Prefix: "/x", Override: true, Routes: []web.Route{
		{Method: http.MethodGet, Path: "/", Handle: answer(http.StatusOK)},
		{Method: http.MethodPost, Path: "/", Handle: answer(http.StatusCreated)},
		{Method: http.MethodDelete, Path: "/{id}", Handle: answer(http.StatusNoContent)},
	}}}})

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

		rec := httptest.NewRecorder()
		router.ServeHTTP(rec, req)

		if rec.Code != c.want {
			t.Errorf("%s %s _method=%q = %d; want %d", c.method, c.path, c.field, rec.Code, c.want)
		}
	}
}

func TestServeWritesTheHeadersStatusAndBodyOfAReply(t *testing.T) {
	t.Parallel()

	rec := httptest.NewRecorder()
	req := httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/", nil)
	web.Serve(func(web.Request) web.Reply { return web.Redirect(http.StatusFound, "/there") }).ServeHTTP(rec, req)

	body, _ := io.ReadAll(rec.Body)
	if rec.Code != http.StatusFound || rec.Header().Get("Location") != "/there" ||
		string(body) != "<a href=\"/there\">Found</a>.\n\n" {
		t.Fatalf("Serve = %d %v %q", rec.Code, rec.Header(), body)
	}

	// The same as net/http's own http.Redirect, byte for byte.
	own := httptest.NewRecorder()
	http.Redirect(own, req, "/there", http.StatusFound)

	if own.Body.String() != string(body) || own.Header().Get("Content-Type") != rec.Header().Get("Content-Type") {
		t.Fatalf("Serve = %q; http.Redirect = %q", body, own.Body.String())
	}
}

func TestStaticHoldsTheVendoredHtmx(t *testing.T) {
	t.Parallel()

	file, err := web.Static().Open("static/htmx.min.js")
	if err != nil {
		t.Fatal(err)
	}

	_ = file.Close()
}
