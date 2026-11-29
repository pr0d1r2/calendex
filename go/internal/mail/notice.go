package mail

import (
	"calendex/internal/web"
	"fmt"
	"strings"
)

// The mail text, word for word the rails mail locale (rails mail README).
const (
	loginSubject = "Your calendex sign-in link"
	loginExpiry  = "The link works once, within 15 minutes. If you did not ask for it, ignore this mail."
	noMeet       = "No Google Meet link: the calendar event was not created."
	momentStart  = "Monday 2 January 2006, 15:04"
	momentClock  = "15:04"
)

// wording is what one booking kind says, and the .ics METHOD it carries
// (empty: none). The owner line takes the booker's name and email.
type wording struct {
	subject string
	booker  string
	owner   string
	method  Method
}

func wordingFor(kind Kind) (wording, bool) {
	switch kind {
	case Confirmation:
		return wording{
			subject: "Confirmed", booker: "Your booking is confirmed.",
			owner: "%s <%s> booked a meeting with you.", method: MethodRequest,
		}, true
	case Reschedule:
		return wording{
			subject: "Rescheduled", booker: "Your booking has moved to a new time.",
			owner: "%s <%s> moved their booking.", method: MethodRequest,
		}, true
	case Cancel:
		return wording{
			subject: "Cancelled", booker: "Your booking is cancelled.",
			owner: "%s <%s> cancelled their booking.", method: MethodCancel,
		}, true
	case Reminder:
		return wording{
			subject: "Reminder", booker: "Your booking starts in 24 hours.",
			owner: "Your meeting with %s <%s> starts in 24 hours.", method: "",
		}, true
	default:
		return wording{}, false
	}
}

// moment is the event and its time in the booker's zone (.:V4), as
// `Intro call, Monday 7 December 2026, 10:00-10:30 (Europe/Warsaw)`.
func moment(booking Booking) (string, error) {
	zone, err := web.LoadLocation(booking.TimeZone)
	if err != nil {
		return "", fmt.Errorf("mail: booker zone: %w", err)
	}

	start := booking.StartAt.In(zone).Format(momentStart)
	end := booking.EndAt.In(zone).Format(momentClock)

	return fmt.Sprintf("%s, %s-%s (%s)", booking.Title, start, end, booking.TimeZone), nil
}

// noticeBody is a booking mail's text for the booker or the owner. Only
// the booker's copy carries the /b/:token link; when the calendar insert
// failed the owner is told the event was not created (.:V6). No calendar
// connected is no failure: the line is left out, as the Meet link is.
func noticeBody(words wording, booking Booking, when string, owner bool) string {
	intro := words.booker
	if owner {
		intro = fmt.Sprintf(words.owner, booking.Name, booking.Email)
	}

	lines := []string{intro, "", "When: " + when}

	switch {
	case booking.MeetURL != "":
		lines = append(lines, "Join with Google Meet: "+booking.MeetURL)
	case owner && booking.MeetFailed:
		lines = append(lines, noMeet)
	}

	if booking.URL != "" && !owner {
		lines = append(lines, "Reschedule or cancel: "+booking.URL)
	}

	return strings.Join(lines, "\n") + "\n"
}

// loginBody is the magic link's text (.:V9).
func loginBody(login Login) string {
	return "Sign in to calendex: " + login.URL + "\n\n" + loginExpiry + "\n"
}
