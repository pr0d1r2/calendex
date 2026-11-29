package mail

import (
	"strings"
	"testing"
	"time"
)

func TestMomentShowsTheBookerZone(t *testing.T) {
	got, err := moment(sampleBooking())
	if err != nil {
		t.Fatal(err)
	}

	if got != "Intro call, Monday 7 December 2026, 10:00-10:30 (Europe/Warsaw)" {
		t.Fatalf("moment = %q", got)
	}
}

// .:V4: the booker's zone across both Warsaw DST changes.
func TestMomentFollowsDaylightSavingInWarsaw(t *testing.T) {
	for want, start := range map[string]time.Time{
		"X, Sunday 29 March 2026, 03:00-03:30 (Europe/Warsaw)":   time.Date(2026, 3, 29, 1, 0, 0, 0, time.UTC),
		"X, Sunday 25 October 2026, 02:30-02:00 (Europe/Warsaw)": time.Date(2026, 10, 25, 0, 30, 0, 0, time.UTC),
	} {
		booking := Booking{Title: "X", StartAt: start, EndAt: start.Add(30 * time.Minute), TimeZone: "Europe/Warsaw"}

		got, err := moment(booking)
		if err != nil || got != want {
			t.Errorf("moment = %q, %v; want %q", got, err, want)
		}
	}
}

func TestMomentRefusesAnUnknownZone(t *testing.T) {
	booking := sampleBooking()
	booking.TimeZone = "Mars/Olympus"

	_, err := moment(booking)
	if err == nil {
		t.Fatal("moment accepted an unknown zone")
	}
}

const when = "Intro call, Monday"

func TestNoticeOpensWithTheIntroAndTheTime(t *testing.T) {
	words, _ := wordingFor(Confirmation)

	got := noticeBody(words, sampleBooking(), when, false)

	want := "Your booking is confirmed.\n\nWhen: Intro call, Monday\n" +
		"Join with Google Meet: https://meet.google.com/abc-defg-hij\n" +
		"Reschedule or cancel: http://localhost:3101/b/abc123\n"
	if got != want {
		t.Fatalf("body = %q, want %q", got, want)
	}
}

func TestNoticeGivesTheOwnerTheMeetLinkButNotTheBookerLink(t *testing.T) {
	words, _ := wordingFor(Confirmation)

	got := noticeBody(words, sampleBooking(), when, true)

	if !strings.HasPrefix(got, "Ada Lovelace <ada@example.com> booked a meeting with you.\n") ||
		!strings.Contains(got, "meet.google.com") || strings.Contains(got, "/b/abc123") {
		t.Fatalf("body = %q", got)
	}
}

// .:V6: the owner hears of a missing Meet link only when the calendar
// insert was tried and failed, never for a calendar not connected.
func TestNoticeTellsTheOwnerWhenTheMeetLinkFailed(t *testing.T) {
	words, _ := wordingFor(Confirmation)
	booking := sampleBooking()
	booking.MeetURL = ""

	if got := noticeBody(words, booking, when, true); strings.Contains(got, "Meet") {
		t.Fatalf("owner body without a calendar = %q; want no Meet line", got)
	}

	booking.MeetFailed = true

	if got := noticeBody(words, booking, when, true); !strings.Contains(got,
		"No Google Meet link: the calendar event was not created.") {
		t.Fatalf("body = %q", got)
	}

	if got := noticeBody(words, booking, when, false); strings.Contains(got, "Meet") {
		t.Fatalf("booker body = %q", got)
	}
}

func TestNoticeLeavesTheBookerLinkOutWithoutOne(t *testing.T) {
	words, _ := wordingFor(Reminder)
	booking := sampleBooking()
	booking.URL = ""

	if got := noticeBody(words, booking, when, false); strings.Contains(got, "Reschedule") {
		t.Fatalf("body = %q", got)
	}
}

func TestNoticeDoesNotEscapePlainText(t *testing.T) {
	words, _ := wordingFor(Cancel)
	booking := sampleBooking()
	booking.Name = "O'Brien & Co"
	booking.Email = "x@example.com"

	got := noticeBody(words, booking, when, true)
	if !strings.HasPrefix(got, "O'Brien & Co <x@example.com> cancelled their booking.") {
		t.Fatalf("body = %q", got)
	}
}

func TestWordingForKnowsNoOtherKind(t *testing.T) {
	if _, ok := wordingFor("invoice"); ok {
		t.Fatal("wordingFor knows invoice")
	}
}

func TestLoginBodyCarriesTheLinkAndItsLimits(t *testing.T) {
	got := loginBody(Login{Email: DefaultOwnerEmail, URL: "http://localhost:3101/login/t0k3n"})

	want := "Sign in to calendex: http://localhost:3101/login/t0k3n\n\n" +
		"The link works once, within 15 minutes. If you did not ask for it, ignore this mail.\n"
	if got != want {
		t.Fatalf("body = %q", got)
	}
}
