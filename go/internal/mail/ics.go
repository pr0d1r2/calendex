package mail

import (
	"errors"
	"fmt"
	"strconv"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"
)

// Method is the iTIP METHOD of an .ics (.:V7).
type Method string

// The two methods a booking's .ics carries (.:V7).
const (
	MethodRequest Method = "REQUEST"
	MethodCancel  Method = "CANCEL"
)

// ProdID is the PRODID of every .ics (rails mail README).
const ProdID = "-//calendex//calendex//EN"

const (
	foldLimit = 75 // octets a content line may hold (RFC 5545 3.1).
	icsStamp  = "20060102T150405Z"
)

// ErrMethod reports a METHOD other than REQUEST or CANCEL.
var ErrMethod = errors.New("mail: method is not REQUEST or CANCEL")

// buildICS is the RFC 5545 text for one booking (mail:V1, .:V7): UID =
// booking id, the caller's SEQUENCE, ORGANIZER = organizer, DTSTAMP =
// stamp. Lines end in CRLF and fold at 75 octets; TEXT values are escaped.
func buildICS(booking Booking, method Method, sequence int, organizer string, stamp time.Time) (string, error) {
	status := "CONFIRMED"

	switch method {
	case MethodRequest:
	case MethodCancel:
		status = "CANCELLED"
	default:
		return "", fmt.Errorf("%w: %q", ErrMethod, method)
	}

	lines := []string{
		"BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:" + ProdID, "METHOD:" + string(method),
		"BEGIN:VEVENT",
		"UID:" + strconv.FormatInt(booking.ID, 10), "SEQUENCE:" + strconv.Itoa(sequence), "STATUS:" + status,
		"DTSTAMP:" + stamp.UTC().Format(icsStamp),
		"DTSTART:" + booking.StartAt.UTC().Format(icsStamp),
		"DTEND:" + booking.EndAt.UTC().Format(icsStamp),
		"ORGANIZER:mailto:" + organizer,
		"ATTENDEE;CN=" + quoteParam(booking.Name) + ";RSVP=TRUE:mailto:" + booking.Email,
		"SUMMARY:" + escapeText(booking.Title),
	}
	if booking.MeetURL != "" {
		lines = append(lines, "LOCATION:"+escapeText(booking.MeetURL))
	}

	lines = append(lines, "END:VEVENT", "END:VCALENDAR")

	var text strings.Builder
	for _, line := range lines {
		text.WriteString(fold(line))
		text.WriteString("\r\n")
	}

	return text.String(), nil
}

// escapeText is TEXT escaping (RFC 5545 3.3.11).
func escapeText(value string) string {
	return strings.NewReplacer(`\`, `\\`, `;`, `\;`, `,`, `\,`, "\r\n", `\n`, "\n", `\n`).Replace(value)
}

// quoteParam is a quoted parameter value (RFC 5545 3.2): DQUOTE and
// control characters cannot appear in one, so they are dropped.
func quoteParam(value string) string {
	kept := strings.Map(func(char rune) rune {
		if char == '"' || unicode.IsControl(char) {
			return -1
		}

		return char
	}, value)

	return `"` + kept + `"`
}

// fold is RFC 5545 3.1 folding: at most 75 octets a line, continuation
// lines start with one space, a character is never cut in two.
func fold(line string) string {
	var folded strings.Builder

	limit := foldLimit
	for len(line) > limit {
		cut := limit
		for !utf8.RuneStart(line[cut]) {
			cut--
		}

		folded.WriteString(line[:cut])
		folded.WriteString("\r\n ")

		line = line[cut:]
		limit = foldLimit - 1
	}

	folded.WriteString(line)

	return folded.String()
}
