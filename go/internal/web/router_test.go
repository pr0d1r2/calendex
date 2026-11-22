package web_test

import (
	"calendex/internal/web"
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestRouterAnswers404OffItsRoutes(t *testing.T) {
	t.Parallel()

	rec := httptest.NewRecorder()
	req := httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/no-such-page", nil)
	web.NewRouter(web.Deps{}).ServeHTTP(rec, req)

	if rec.Code != http.StatusNotFound {
		t.Fatalf("GET /no-such-page = %d; want 404", rec.Code)
	}
}
