package web_test

import (
	"calendex/internal/web"
	"strings"
	"testing"
)

func TestLayoutLoadsHtmxAndEscapesTheTitle(t *testing.T) {
	t.Parallel()

	var page strings.Builder

	err := web.Layout("<Slots>").Render(t.Context(), &page)
	if err != nil {
		t.Fatal(err)
	}

	for _, want := range []string{
		`<script src="/static/htmx.min.js"></script>`,
		"<title>&lt;Slots&gt;</title>",
	} {
		if !strings.Contains(page.String(), want) {
			t.Errorf("Layout() lacks %s in %s", want, page.String())
		}
	}
}
