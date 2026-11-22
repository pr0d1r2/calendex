package web_test

import (
	"calendex/internal/testdb"
	"calendex/internal/web"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5/pgxpool"
)

func get(t *testing.T, pool *pgxpool.Pool, path string) *httptest.ResponseRecorder {
	t.Helper()

	rec := httptest.NewRecorder()
	req := httptest.NewRequestWithContext(t.Context(), http.MethodGet, path, nil)
	web.NewRouter(web.Deps{DB: pool}).ServeHTTP(rec, req)

	return rec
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
