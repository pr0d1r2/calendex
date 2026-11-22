package web_test

import (
	"calendex/internal/web"
	"testing"
)

func TestCSRFTokenIsWhatWithCSRFTokenSet(t *testing.T) {
	t.Parallel()

	if got := web.CSRFToken(web.WithCSRFToken(t.Context(), "tok")); got != "tok" {
		t.Fatalf("CSRFToken() = %q; want %q", got, "tok")
	}
}

func TestCSRFTokenIsEmptyWhenNoneWasSet(t *testing.T) {
	t.Parallel()

	if got := web.CSRFToken(t.Context()); got != "" {
		t.Fatalf("CSRFToken() = %q on a bare context; want empty", got)
	}
}
