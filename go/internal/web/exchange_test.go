package web_test

import (
	"calendex/internal/web"
	"context"
	"errors"
	"io"
	"net/http"
	"slices"
	"testing"

	"github.com/a-h/templ"
)

var errBroken = errors.New("broken")

// htmlType is the type a page and a GET redirect send.
const htmlType = "text/html; charset=utf-8"

func header(resp web.Response) map[string]string {
	got := map[string]string{}
	for _, h := range resp.Header {
		got[h.Name] = h.Value
	}

	return got
}

func TestPageRendersHTMLWithItsStatus(t *testing.T) {
	t.Parallel()

	resp := web.Page(http.StatusTeapot, templ.Raw("<p>ok</p>"), "nope").Resolve(t.Context(), http.MethodGet)

	if resp.Status != http.StatusTeapot || string(resp.Body) != "<p>ok</p>" ||
		!slices.Equal(resp.Header, []web.Header{{Name: "Content-Type", Value: htmlType}}) {
		t.Fatalf("Page = %d %v %q", resp.Status, resp.Header, resp.Body)
	}
}

func TestAPageThatFailsIsA500WithItsText(t *testing.T) {
	t.Parallel()

	broken := templ.ComponentFunc(func(context.Context, io.Writer) error { return errBroken })
	resp := web.Page(http.StatusOK, broken, "could not render").Resolve(t.Context(), http.MethodGet)

	if resp.Status != http.StatusInternalServerError || string(resp.Body) != "could not render\n" ||
		header(resp)["X-Content-Type-Options"] != "nosniff" {
		t.Fatalf("failing Page = %d %v %q; want http.Error's 500", resp.Status, resp.Header, resp.Body)
	}
}

func TestErrorIsWhatHTTPErrorWrites(t *testing.T) {
	t.Parallel()

	resp := web.NotFound().Resolve(t.Context(), http.MethodPost)
	got := header(resp)

	if resp.Status != http.StatusNotFound || string(resp.Body) != "404 page not found\n" ||
		got["Content-Type"] != "text/plain; charset=utf-8" || got["X-Content-Type-Options"] != "nosniff" {
		t.Fatalf("NotFound = %d %v %q", resp.Status, resp.Header, resp.Body)
	}
}

func TestRedirectIsWhatHTTPRedirectWrites(t *testing.T) {
	t.Parallel()

	for _, c := range []struct {
		method, ctype, body string
	}{
		{http.MethodGet, htmlType, "<a href=\"/a?b=1&amp;c=2\">See Other</a>.\n\n"},
		{http.MethodHead, htmlType, ""},
		{http.MethodPost, "", ""},
	} {
		resp := web.Redirect(http.StatusSeeOther, "/a?b=1&c=2").Resolve(t.Context(), c.method)
		got := header(resp)

		if resp.Status != http.StatusSeeOther || got["Location"] != "/a?b=1&c=2" ||
			got["Content-Type"] != c.ctype || string(resp.Body) != c.body {
			t.Errorf("Redirect for %s = %d %v %q", c.method, resp.Status, resp.Header, resp.Body)
		}
	}
}

func TestTextIsThePlainBody(t *testing.T) {
	t.Parallel()

	resp := web.Text(http.StatusOK, "ok\n").Resolve(t.Context(), http.MethodGet)

	if resp.Status != http.StatusOK || string(resp.Body) != "ok\n" || len(resp.Header) != 1 {
		t.Fatalf("Text = %d %v %q", resp.Status, resp.Header, resp.Body)
	}
}

func TestStatusAndLocationAreWhatTheReplyWasMadeWith(t *testing.T) {
	t.Parallel()

	moved := web.Redirect(http.StatusFound, "/x")
	if moved.Status() != http.StatusFound || moved.Location() != "/x" {
		t.Fatalf("Redirect = %d %q", moved.Status(), moved.Location())
	}

	if text := web.Text(http.StatusOK, "/x"); text.Location() != "" || text.Status() != http.StatusOK {
		t.Fatalf("Text Location = %q; want none", text.Location())
	}
}
