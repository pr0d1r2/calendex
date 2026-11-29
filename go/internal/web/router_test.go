package web_test

import (
	"calendex/internal/testdb"
	"calendex/internal/web"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/go-chi/chi/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

func get(t *testing.T, pool *pgxpool.Pool, path string) *httptest.ResponseRecorder {
	t.Helper()

	rec := httptest.NewRecorder()
	req := httptest.NewRequestWithContext(t.Context(), http.MethodGet, path, nil)
	web.NewRouter(web.Deps{DB: pool}).ServeHTTP(rec, req)

	return rec
}

func TestRouterMountsTheNodesMiddlewareAndRoutes(t *testing.T) {
	t.Parallel()

	tag := func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			w.Header().Set("X-Node", "seen")
			next.ServeHTTP(w, r)
		})
	}
	mount := func(router chi.Router) {
		router.Get("/node", func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(http.StatusTeapot) })
	}

	rec := httptest.NewRecorder()
	req := httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/node", nil)
	web.NewRouter(web.Deps{Middleware: []func(http.Handler) http.Handler{tag}, Routes: []func(chi.Router){mount}}).
		ServeHTTP(rec, req)

	if rec.Code != http.StatusTeapot || rec.Header().Get("X-Node") != "seen" {
		t.Fatalf("GET /node = %d, X-Node %q; want 418 through the middleware", rec.Code, rec.Header().Get("X-Node"))
	}
}

func TestRouterAnswers404OffItsRoutes(t *testing.T) {
	t.Parallel()

	if rec := get(t, nil, "/no-such-page"); rec.Code != http.StatusNotFound {
		t.Fatalf("GET /no-such-page = %d; want 404", rec.Code)
	}
}

func TestRouterServesTheVendoredHtmx(t *testing.T) {
	t.Parallel()

	rec := get(t, nil, "/static/htmx.min.js")
	if rec.Code != http.StatusOK || !strings.HasPrefix(rec.Body.String(), "var htmx=") {
		t.Fatalf("GET /static/htmx.min.js = %d %.20q; want 200 with htmx", rec.Code, rec.Body.String())
	}

	if rec := get(t, nil, "/static/README.md"); rec.Code != http.StatusNotFound {
		t.Fatalf("GET /static/README.md = %d; want 404, the note is not served", rec.Code)
	}
}

// go V5: /static/ answers as on Fiber: no directory listing, GET only.
func TestRouterServesStaticFilesOnlyByGet(t *testing.T) {
	t.Parallel()

	if rec := get(t, nil, "/static/"); rec.Code != http.StatusNotFound || rec.Body.String() != "404 page not found\n" {
		t.Fatalf("GET /static/ = %d %.40q; want 404, no listing", rec.Code, rec.Body.String())
	}

	rec := httptest.NewRecorder()
	req := httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/static/htmx.min.js", nil)
	web.NewRouter(web.Deps{}).ServeHTTP(rec, req)

	if rec.Code != http.StatusMethodNotAllowed {
		t.Fatalf("POST /static/htmx.min.js = %d; want 405", rec.Code)
	}
}

// Root §I: GET /up is 200 when the database answers, in one query.
func TestUpIs200WhenTheDatabaseAnswers(t *testing.T) {
	t.Parallel()

	pool, queries := testdb.Pool(t)
	rec := get(t, pool, "/up")

	if rec.Code != http.StatusOK || rec.Body.String() != "ok\n" {
		t.Fatalf("GET /up = %d %q; want 200 \"ok\\n\"", rec.Code, rec.Body.String())
	}

	if queries.Count() != 1 {
		t.Fatalf("GET /up sent %d queries; budget is 1", queries.Count())
	}
}

func TestUpIs503WhenTheDatabaseDoesNotAnswer(t *testing.T) {
	t.Parallel()

	pool, err := pgxpool.New(t.Context(), "postgres://postgres@127.0.0.1:1/none")
	if err != nil {
		t.Fatal(err)
	}

	t.Cleanup(pool.Close)

	if rec := get(t, pool, "/up"); rec.Code != http.StatusServiceUnavailable {
		t.Fatalf("GET /up = %d with no database; want 503", rec.Code)
	}
}
