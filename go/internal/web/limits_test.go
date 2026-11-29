package web_test

import (
	"calendex/internal/web"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

// A body over BodyLimit is refused before any middleware parses a form,
// 413 as Fiber answers it; a chunked one is cut at the limit.
func TestRouterRefusesABodyOverTheLimit(t *testing.T) {
	t.Parallel()

	var read error

	parse := func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			_, read = io.ReadAll(r.Body)
			next.ServeHTTP(w, r)
		})
	}
	router := web.NewRouter(web.Deps{Middleware: []func(http.Handler) http.Handler{parse}})
	big := strings.Repeat("a", web.BodyLimit+1)

	rec := httptest.NewRecorder()
	router.ServeHTTP(rec, httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/up", strings.NewReader(big)))

	if rec.Code != http.StatusRequestEntityTooLarge || rec.Body.String() != "Request Entity Too Large\n" || read != nil {
		t.Fatalf("POST of %d bytes = %d %q; want 413 before the middleware", len(big), rec.Code, rec.Body.String())
	}

	chunked := httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/up", strings.NewReader(big))
	chunked.ContentLength = -1

	router.ServeHTTP(httptest.NewRecorder(), chunked)

	if _, ok := errors.AsType[*http.MaxBytesError](read); !ok {
		t.Fatalf("a chunked body over the limit read with %v; want *http.MaxBytesError", read)
	}
}
