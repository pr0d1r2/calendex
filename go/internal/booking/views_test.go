package booking

import (
	"calendex/internal/availability"
	"calendex/internal/calendar"
	"calendex/internal/mail"
	"testing"
	"time"
)

func TestTitleIsTheEventTypeNameEvenSwitchedOff(t *testing.T) {
	w := newWorld(t)
	w.exec(`UPDATE event_types SET active = false WHERE id = $1`, w.offering.ID)

	title, err := w.b.title(t.Context(), w.offering.ID)
	if err != nil || title != introName {
		t.Fatalf("title = %q, %v; want Intro call", title, err)
	}
}

func TestTitleFallsBackWhenTheEventTypeIsGone(t *testing.T) {
	w := newWorld(t)
	w.exec(`DELETE FROM event_types WHERE id = $1`, w.offering.ID)

	title, err := w.b.title(t.Context(), w.offering.ID)
	if err != nil || title != "Meeting" {
		t.Fatalf("title = %q, %v; want Meeting", title, err)
	}
}

func TestTitleReportsAnEventTypeItCannotRead(t *testing.T) {
	t.Parallel()

	b := New(Config{}, nil, Deps{Hours: brokenHours(t)})

	_, err := b.title(t.Context(), 1)
	if err == nil {
		t.Fatal("title with availability failing = nil error")
	}
}

func TestInviteCarriesTheIDTitleUTCTimesAndBooker(t *testing.T) {
	t.Parallel()

	rec := record{ID: 4, StartAt: at(9, 0), EndAt: at(9, 30), Email: adaEmail}

	got := invite(rec, introName)
	if got != (calendar.Invite{ID: 4, Summary: introName, StartAt: at(9, 0), EndAt: at(9, 30), Email: adaEmail}) {
		t.Fatalf("invite = %+v", got)
	}
}

func TestMailOfCarriesTheZoneMeetLinkSequenceAndURL(t *testing.T) {
	t.Parallel()

	rec := record{
		ID: 4, StartAt: at(9, 0), EndAt: at(9, 30), Name: shortName, Email: adaEmail,
		TZ: utcName, MeetURL: meetX, Sequence: 2,
	}

	got := mailOf(rec, introName, "http://localhost:3103/b/t")
	want := mail.Booking{
		ID: 4, Title: introName, StartAt: at(9, 0), EndAt: at(9, 30), Name: shortName, Email: adaEmail,
		TimeZone: utcName, URL: "http://localhost:3103/b/t", MeetURL: meetX, Sequence: 2,
	}

	if got != want {
		t.Fatalf("mailOf = %+v; want %+v", got, want)
	}
}

func TestLinkIsTheBookingPageOnTheLocalServer(t *testing.T) {
	t.Parallel()

	b := New(Config{BaseURL: localBase}, nil, Deps{})
	if got := b.link("tok"); got != "http://localhost:3103/b/tok" {
		t.Fatalf("link = %s", got)
	}
}

func TestMinutesAndWhenAreTheRailsFormats(t *testing.T) {
	t.Parallel()

	if got := minutes(availability.Offering{DurationMin: 45}); got != "45 min" {
		t.Errorf("minutes = %q; want 45 min", got)
	}

	if got := when(at(9, 0), at(9, 30), warsaw(t)); got != "Monday 7 December 2026, 09:00-09:30" {
		t.Errorf("when = %q", got)
	}

	if got := when(at(9, 0), at(9, 30), time.UTC); got != "Monday 7 December 2026, 08:00-08:30" {
		t.Errorf("when in UTC = %q", got)
	}
}
