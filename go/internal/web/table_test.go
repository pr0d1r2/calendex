package web_test

import (
	"calendex/internal/web"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"
)

func posted(t *testing.T, method string, form url.Values) web.Request { //nolint:ireturn // what OverrideMethod reads.
	t.Helper()

	req := httptest.NewRequestWithContext(t.Context(), method, "/", strings.NewReader(form.Encode()))
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")

	return web.NetRequest(req)
}

// availability:V3: only a POST's _method of PATCH, PUT or DELETE counts.
func TestOverrideMethodReadsAPostsMethodField(t *testing.T) {
	t.Parallel()

	for _, c := range []struct {
		method, field, want string
		ok                  bool
	}{
		{http.MethodPost, "delete", http.MethodDelete, true},
		{http.MethodPost, "PATCH", http.MethodPatch, true},
		{http.MethodPost, "put", http.MethodPut, true},
		{http.MethodPost, "get", "", false},
		{http.MethodPost, "", "", false},
		{http.MethodGet, "delete", "", false},
	} {
		got, ok := web.OverrideMethod(posted(t, c.method, url.Values{web.MethodField: {c.field}}))
		if got != c.want || ok != c.ok {
			t.Errorf("%s with _method=%q = %q, %v; want %q, %v", c.method, c.field, got, ok, c.want, c.ok)
		}
	}
}
