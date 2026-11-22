package availability

import (
	"calendex/internal/availability/queries"
	"strings"
	"testing"
)

func TestEventTypesPageListsEachOneWithItsLinksAndState(t *testing.T) {
	t.Parallel()

	page := renderHTML(t, EventTypesPage([]queries.EventType{
		{ID: 3, Name: introCall, Slug: "intro-30", DurationMin: 30, Active: true},
		{ID: 4, Name: "Hidden", Slug: "hidden", DurationMin: 1, Active: false},
	}, ""))
	assertHas(t, page,
		"<h1>Event types</h1>", `<a href="/admin/event_types/new" id="new-event-type">New event type</a>`,
		`<table id="event-types">`, `<tr id="event-type-3">`,
		`<td><a href="/admin/event_types/3/edit">Intro call</a></td>`, `<td><a href="/intro-30">intro-30</a></td>`,
		"<td>30 minutes</td>", "Active", `<tr id="event-type-4">`, "<td>1 minute</td>", "Inactive",
		`id="delete-event-type-3"`, `action="/admin/event_types/3"`)
}

// rails availability README: field names event_type[...].
func TestNewEventTypePagePostsEveryFieldToTheList(t *testing.T) {
	t.Parallel()

	page := renderHTML(t, NewEventTypePage(newEventTypeForm(), nil, "Saved."))
	assertHas(t, page,
		"<h1>New event type</h1>", `<p id="notice">Saved.</p>`,
		`<form id="event-type-form" action="/admin/event_types" accept-charset="UTF-8" method="post">`,
		`name="authenticity_token"`, `name="event_type[name]"`, `name="event_type[slug]"`, `pattern="[a-z0-9\-]+"`,
		`name="event_type[duration_min]" id="event_type_duration_min" value="" required min="5" max="480"`,
		`name="event_type[buffer_before_min]" id="event_type_buffer_before_min" value="0" required min="0"`,
		`name="event_type[buffer_after_min]"`, `name="event_type[min_notice_min]"`,
		`name="event_type[horizon_days]" id="event_type_horizon_days" value="60" required min="1"`,
		`name="event_type[questions_text]"`,
		`<input name="event_type[active]" type="hidden" value="0" autocomplete="off">`,
		`name="event_type[active]" id="event_type_active" checked`, `value="Save"`)

	if strings.Contains(page, `name="_method"`) || strings.Contains(page, `id="errors"`) {
		t.Fatalf("the new form sends a _method or shows errors: %s", page)
	}
}

func TestEditEventTypePageSendsPatchToTheRow(t *testing.T) {
	t.Parallel()

	form := newEventTypeForm()
	form.Active = "0"
	form.QuestionsText = "Topic *\n<b>"

	page := renderHTML(t, EditEventTypePage(9, introCall, form, []string{"Name can't be blank"}, ""))
	assertHas(t, page,
		"<h1>Edit Intro call</h1>", `action="/admin/event_types/9"`,
		`<input type="hidden" name="_method" value="patch" autocomplete="off">`,
		`<ul id="errors"><li>Name can&#39;t be blank</li></ul>`, ">Topic *\n&lt;b&gt;</textarea>")

	if strings.Contains(page, "checked") {
		t.Fatalf("an inactive form shows the box ticked: %s", page)
	}
}
