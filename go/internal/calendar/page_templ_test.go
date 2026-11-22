package calendar

import (
	"strings"
	"testing"
)

func renderPage(t *testing.T, connected bool, notice, alert string) string {
	t.Helper()

	var out strings.Builder

	err := Page(connected, notice, alert).Render(t.Context(), &out)
	if err != nil {
		t.Fatal(err)
	}

	return out.String()
}

func TestPageWhileDisconnectedOffersTheConnectLink(t *testing.T) {
	t.Parallel()

	html := renderPage(t, false, "", "")

	for _, want := range []string{
		"<title>Calendar - Calendex</title>", "<h1>Google Calendar</h1>",
		`<p id="calendar-status" data-connected="false">`,
		`<a id="calendar-connect" href="/admin/calendar/connect">Connect Google Calendar</a>`,
		`id="logout-form"`,
	} {
		if !strings.Contains(html, want) {
			t.Errorf("Page(disconnected) lacks %s in %s", want, html)
		}
	}

	if strings.Contains(html, "calendar-disconnect-form") || strings.Contains(html, "calendar-notice") ||
		strings.Contains(html, "calendar-alert") {
		t.Fatalf("Page(disconnected) = %s; want no disconnect form, no flash", html)
	}
}

func TestPageWhileConnectedOffersTheDisconnectFormWithCSRF(t *testing.T) {
	t.Parallel()

	html := renderPage(t, true, "", "")
	form := `<form id="calendar-disconnect-form" action="/admin/calendar/disconnect" method="post">` +
		`<input type="hidden" name="authenticity_token"`

	if !strings.Contains(html, form) || !strings.Contains(html, `data-connected="true"`) ||
		strings.Contains(html, `id="calendar-connect"`) {
		t.Fatalf("Page(connected) = %s; want the disconnect form with the token", html)
	}
}

func TestPageShowsTheNoticeAndTheAlertEscaped(t *testing.T) {
	t.Parallel()

	html := renderPage(t, false, "<b>done</b>", "a & b")
	if !strings.Contains(html, `<p id="calendar-notice">&lt;b&gt;done&lt;/b&gt;</p>`) ||
		!strings.Contains(html, `<p id="calendar-alert">a &amp; b</p>`) {
		t.Fatalf("Page(flashes) = %s; want both, escaped", html)
	}
}
