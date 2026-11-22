package booking

import (
	"calendex/internal/availability"
	"strings"
	"testing"
	"time"

	"github.com/a-h/templ"
)

// html renders a component; outside a request its CSRF token is empty.
func html(t *testing.T, component templ.Component) string {
	t.Helper()

	var out strings.Builder

	err := component.Render(t.Context(), &out)
	if err != nil {
		t.Fatal(err)
	}

	return out.String()
}

// mustHave fails the test for each of wants missing from page.
func mustHave(t *testing.T, page string, wants ...string) {
	t.Helper()

	for _, want := range wants {
		if !strings.Contains(page, want) {
			t.Errorf("page lacks %s in %s", want, page)
		}
	}
}

// mustLack fails the test for each of unwanted present in page.
func mustLack(t *testing.T, page string, unwanted ...string) {
	t.Helper()

	for _, word := range unwanted {
		if strings.Contains(page, word) {
			t.Errorf("page has %s in %s", word, page)
		}
	}
}

// chat is an event type with one required and one optional question.
func chat() availability.Offering {
	return availability.Offering{
		ID: 3, Slug: "chat", Name: "Chat", DurationMin: 30, Questions: []availability.Question{
			{Key: topicKey, Label: topicLabel, Required: true}, {Key: notesKey, Label: notesLabel},
		},
	}
}

// aWeek is the week from Monday 7 December in zone with two Monday slots.
func aWeek(t *testing.T, zone *time.Location, down bool) week {
	t.Helper()

	return week{offering: chat(), zone: zone, first: monday, starts: []time.Time{at(9, 0), at(9, 30)}, googleDown: down}
}

func TestTheIndexLinksEachEventTypeBySlugWithItsLength(t *testing.T) {
	t.Parallel()

	page := html(t, indexPage([]availability.Offering{chat()}))
	mustHave(t, page, "<title>Book a meeting - Calendex</title>", `<ul id="event-types">`,
		`<li id="event-type-chat"><a href="/chat">Chat</a> 30 min</li>`)
	mustLack(t, page, "no-event-types")
}

func TestTheIndexSaysWhenThereIsNothingToBook(t *testing.T) {
	t.Parallel()

	page := html(t, indexPage(nil))
	mustHave(t, page, `<p id="no-event-types">Nothing to book right now.</p>`)
	mustLack(t, page, `<ul id="event-types">`)
}

func TestTheSlotPagePostsOneFormWithTheFieldsAndTheSlotsInside(t *testing.T) {
	t.Parallel()

	page := html(t, slotPage(aWeek(t, warsaw(t), false), slotForm{}))
	mustHave(t, page, "<title>Chat - Calendex</title>",
		`<form id="booking-form" action="/chat/bookings" accept-charset="UTF-8" method="post">`,
		`<input type="hidden" name="authenticity_token" value="">`,
		`<input value="Europe/Warsaw" autocomplete="off" type="hidden" name="tz" id="tz">`,
		`name="name" id="name"`, `type="email" name="email" id="email"`,
		`<label for="answers_topic">Topic</label> (required)`,
		`<input value="" required autocomplete="off" type="text" name="answers[topic]" id="answers_topic">`,
		`<label for="answers_notes">Notes</label> <input value="" autocomplete="off" type="text" name="answers[notes]"`)
	mustLack(t, page, `id="errors"`)

	if strings.Index(page, `id="slot-`) > strings.Index(page, "</form>") {
		t.Fatal("the slot buttons are outside the form")
	}
}

func TestTheSlotPageShowsTheReasonsKeepingWhatWasTyped(t *testing.T) {
	t.Parallel()

	form := slotForm{
		name: shortName, email: "ada@", answers: map[string]string{notesKey: "<b>hi</b>"},
		errs: []string{"Email is invalid", "Topic needs an answer"},
	}

	page := html(t, slotPage(aWeek(t, warsaw(t), false), form))
	mustHave(t, page, `<div id="errors"><p>The booking was not made:</p><ul><li>Email is invalid</li>`,
		`<li>Topic needs an answer</li>`, `value="Ada"`, `value="ada@"`, `value="&lt;b&gt;hi&lt;/b&gt;"`)
}

func TestTheDaysGiveEachSlotASubmitNamedStartAtWithItsUnixID(t *testing.T) {
	t.Parallel()

	page := html(t, days(aWeek(t, warsaw(t), false), "/chat"))
	mustHave(t, page, `<p id="time-zone">Times in Europe/Warsaw</p>`,
		`<button type="submit" name="start_at" value="2026-12-07T08:00:00Z" id="slot-1796630400">09:00</button>`,
		`<section id="day-2026-12-07"><h2>Monday 7 December 2026</h2>`,
		`<section id="day-2026-12-08"><h2>Tuesday 8 December 2026</h2><p>No free times</p>`,
		`<section id="day-2026-12-13">`,
		`<a id="previous-week" href="/chat?tz=Europe%2FWarsaw&amp;week=2026-11-30">Previous week</a>`,
		`<a id="next-week" href="/chat?tz=Europe%2FWarsaw&amp;week=2026-12-14">Next week</a>`)
	mustLack(t, page, "google-notice", "day-2026-12-14")
}

func TestTheDaysShowTheTimesInTheZone(t *testing.T) {
	t.Parallel()

	page := html(t, days(aWeek(t, time.UTC, false), "/chat"))
	mustHave(t, page, `id="slot-1796630400">08:00</button>`, "Times in UTC", "?tz=UTC&amp;week=2026-12-14")
}

func TestTheDaysSayWhenGoogleBusyIsLeftOut(t *testing.T) {
	t.Parallel()

	mustHave(t, html(t, days(aWeek(t, warsaw(t), true), "/chat")),
		`<p id="google-notice">The owner's calendar cannot be reached; these times may include busy ones.</p>`)
}

func TestTheProblemPageShowsTheMessageAndTheWayBack(t *testing.T) {
	t.Parallel()

	mustHave(t, html(t, problemPage("Nope & gone")), "<title>Calendex</title>",
		`<p id="problem">Nope &amp; gone</p>`, `<a href="/">Back to the start</a>`)
}

func TestTheConfirmationShowsWhatWhenAndTheActions(t *testing.T) {
	t.Parallel()

	rec := record{StartAt: at(9, 0), EndAt: at(9, 30), TZ: warsawName, MeetURL: meetX}

	page := html(t, confirmationPage(rec, "Chat", "tok", warsaw(t)))
	mustHave(t, page, "<title>Your booking - Calendex</title>",
		`<h1 id="booking-status" data-status="active">Booked: Chat</h1>`,
		`<p id="booking-when">Monday 7 December 2026, 09:00-09:30 (Europe/Warsaw)</p>`,
		`<a id="meet-link" href="https://meet.google.com/x">Google Meet</a>`,
		`<a id="reschedule-link" href="/b/tok/reschedule">Pick another time</a>`,
		`<form class="button_to" method="post" action="/b/tok/cancel" id="cancel-form">`+
			`<button type="submit">Cancel the booking</button>`+
			`<input type="hidden" name="authenticity_token" value="`, `"></form>`)
}

func TestTheConfirmationLeavesTheMeetLinkOutUntilThereIsOne(t *testing.T) {
	t.Parallel()

	page := html(t, confirmationPage(record{StartAt: at(9, 0), EndAt: at(9, 30), TZ: utcName}, "Chat", "tok", time.UTC))
	mustHave(t, page, "08:00-08:30 (UTC)", "cancel-form")
	mustLack(t, page, "meet-link")
}

func TestACancelledConfirmationSaysSoOfferingNothing(t *testing.T) {
	t.Parallel()

	rec := record{
		StartAt: at(9, 0), EndAt: at(9, 30), TZ: utcName, MeetURL: meetX, CancelledAt: &testNow,
	}

	page := html(t, confirmationPage(rec, "Chat", "tok", time.UTC))
	mustHave(t, page, `<h1 id="booking-status" data-status="cancelled">Cancelled: Chat</h1>`)
	mustLack(t, page, "cancel-form", "reschedule-link", "meet-link")
}

func TestTheReschedulePagePostsTheSlotsToItsOwnPath(t *testing.T) {
	t.Parallel()

	page := html(t, reschedulePage(aWeek(t, warsaw(t), false), "tok"))
	mustHave(t, page, "<title>Reschedule - Calendex</title>", "<h1>Pick a new time for Chat</h1>",
		`<a id="keep-time" href="/b/tok">Keep the current time</a>`,
		`<form id="reschedule-form" action="/b/tok/reschedule" accept-charset="UTF-8" method="post">`+
			`<input type="hidden" name="authenticity_token" value="">`,
		`id="slot-1796630400"`, `href="/b/tok/reschedule?tz=Europe%2FWarsaw&amp;week=2026-12-14"`)
	mustLack(t, page, `name="tz"`, `name="name"`)
}
