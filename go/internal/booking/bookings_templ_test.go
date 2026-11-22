package booking

import "testing"

func TestTheBookingsPageShowsWhenWhatWhoAndStatusInTheOwnerZone(t *testing.T) {
	t.Parallel()

	rows := []listed{
		{id: 1, startAt: at(9, 0), endAt: at(9, 30), title: introName, name: shortName, email: adaEmail},
		{
			id: 2, startAt: at(10, 0), endAt: at(10, 30), title: "Meeting", name: "Bob", email: "bob@example.com",
			cancelled: true,
		},
	}

	page := html(t, bookingsPage(rows, warsaw(t)))
	mustHave(t, page, "<title>Bookings - Calendex</title>", "<h1>Bookings</h1>", `<table id="bookings">`,
		"<th>When (Europe/Warsaw)</th><th>What</th><th>Who</th><th>Status</th>",
		`<tr id="booking-1"><td>Monday 7 December 2026, 09:00-09:30</td><td>Intro call</td>`+
			`<td>Ada &lt;<a href="mailto:ada@example.com">ada@example.com</a>&gt;</td><td>Booked</td></tr>`,
		`<tr id="booking-2">`, "<td>Meeting</td>", "<td>Cancelled</td>")
	mustLack(t, page, "no-bookings")
}

func TestTheBookingsPageSaysWhenThereAreNone(t *testing.T) {
	t.Parallel()

	page := html(t, bookingsPage(nil, warsaw(t)))
	mustHave(t, page, `<p id="no-bookings">No bookings from today on.</p>`)
	mustLack(t, page, "<table")
}

func TestTheBookingsPageHasTheAdminNavAndTheSignOutForm(t *testing.T) {
	t.Parallel()

	mustHave(t, html(t, bookingsPage(nil, warsaw(t))),
		`<nav id="admin-nav" aria-label="Event types, availability, overrides and calendar">`,
		`<a href="/admin/event_types">Event types</a>`, `<a href="/admin/availability">Availability</a>`,
		`<a href="/admin/overrides">Overrides</a>`, `<a href="/admin/calendar">Calendar</a>`,
		`<form id="logout-form" action="/logout" method="post">`)
}
