package web_test

import (
	"calendex/internal/web"
	"context"
	"strings"
	"testing"
)

func renderLayout(ctx context.Context, t *testing.T) string {
	t.Helper()

	var page strings.Builder

	err := web.Layout("<Slots>").Render(ctx, &page) //nolint:contextcheck // templ takes the context at Render.
	if err != nil {
		t.Fatal(err)
	}

	return page.String()
}

func TestLayoutLoadsHtmxAndEscapesTheTitle(t *testing.T) {
	t.Parallel()

	page := renderLayout(t.Context(), t)
	for _, want := range []string{
		`<script src="/static/htmx.min.js"></script>`,
		"<title>&lt;Slots&gt;</title>",
	} {
		if !strings.Contains(page, want) {
			t.Errorf("Layout() lacks %s in %s", want, page)
		}
	}

	if strings.Contains(page, "csrf-token") {
		t.Errorf("Layout() has a csrf-token meta with no token: %s", page)
	}
}

func TestLayoutCarriesTheCSRFTokenMeta(t *testing.T) {
	t.Parallel()

	page := renderLayout(web.WithCSRFToken(t.Context(), `a"b`), t)
	if want := `<meta name="csrf-token" content="a&#34;b">`; !strings.Contains(page, want) {
		t.Fatalf("Layout() lacks %s in %s", want, page)
	}
}
