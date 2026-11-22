package availability

import (
	"strings"
	"testing"

	"github.com/a-h/templ"
)

// renderHTML is component rendered with no session: CSRF fields empty.
func renderHTML(t *testing.T, component templ.Component) string {
	t.Helper()

	var page strings.Builder

	err := component.Render(t.Context(), &page)
	if err != nil {
		t.Fatal(err)
	}

	return page.String()
}

func assertHas(t *testing.T, page string, wants ...string) {
	t.Helper()

	for _, want := range wants {
		if !strings.Contains(page, want) {
			t.Errorf("page lacks %s in\n%s", want, page)
		}
	}
}

// rails availability README: #admin-nav, #logout-form, the h1, #notice.
func TestAdminPageCarriesTheNavTheLogoutFormAndTheHeading(t *testing.T) {
	t.Parallel()

	page := renderHTML(t, AdminPage("Event types", "Saved <now>."))
	assertHas(t, page,
		"<title>Event types - Calendex</title>", `<nav id="admin-nav">`, `<a href="/admin">Bookings</a>`,
		`<a href="/admin/event_types">Event types</a>`, `<a href="/admin/availability">Weekly availability</a>`,
		`<a href="/admin/overrides">Date overrides</a>`, `<a href="/admin/calendar">Calendar</a>`,
		`<form id="logout-form"`, "<h1>Event types</h1>", `<p id="notice">Saved &lt;now&gt;.</p>`)
}

func TestAdminPageShowsNoNoticeWithoutOne(t *testing.T) {
	t.Parallel()

	if page := renderHTML(t, AdminPage("Event types", "")); strings.Contains(page, `id="notice"`) {
		t.Fatalf("AdminPage has a notice with none given: %s", page)
	}
}

func TestErrorListShowsEachReasonEscaped(t *testing.T) {
	t.Parallel()

	page := renderHTML(t, errorList([]string{slugInvalid, "<b>"}))
	if page != `<ul id="errors"><li>Slug is invalid</li><li>&lt;b&gt;</li></ul>` {
		t.Fatalf("errorList() = %s", page)
	}

	if page := renderHTML(t, errorList(nil)); page != "" {
		t.Fatalf("errorList(nil) = %q; want nothing", page)
	}
}

// .:V11: DELETE travels as POST with `_method`, with the CSRF field.
func TestDeleteButtonPostsADeleteWithTheCSRFField(t *testing.T) {
	t.Parallel()

	page := renderHTML(t, deleteButton("delete-rule-7", "/admin/availability/7"))
	assertHas(t, page,
		`<form class="button_to" method="post" action="/admin/availability/7" id="delete-rule-7">`,
		`<input type="hidden" name="_method" value="delete" autocomplete="off">`,
		`<input type="hidden" name="authenticity_token"`, `<button type="submit">Delete</button>`)
}
