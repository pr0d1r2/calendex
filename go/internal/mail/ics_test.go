package mail

import (
	"errors"
	"fmt"
	"strings"
	"testing"
	"time"
)

// icalProp is one property as a strict RFC 5545 reader sees it.
type icalProp struct {
	value  string
	params map[string]string
}

// icalComp is one component: its properties and nested components.
type icalComp struct {
	name  string
	props map[string][]icalProp
	comps []*icalComp
}

// parseICal is the test's strict RFC 5545 reader (rails mail README: the
// stack has no standard one, Go no more than Ruby): CRLF line ends,
// 75-octet lines, unfolding, BEGIN/END nesting, parameter quoting and
// TEXT escaping are all checked, and any breach fails the test.
func parseICal(t *testing.T, text string) *icalComp {
	t.Helper()

	root, err := readICal(text)
	if err != nil {
		t.Fatalf("not RFC 5545: %v\n%s", err, text)
	}

	return root
}

// errICal is every breach the strict reader finds.
var errICal = errors.New("not RFC 5545")

func readICal(text string) (*icalComp, error) {
	if !strings.HasSuffix(text, "\r\n") {
		return nil, fmt.Errorf("%w: does not end in CRLF", errICal)
	}

	var lines []string

	for raw := range strings.SplitSeq(strings.TrimSuffix(text, "\r\n"), "\r\n") {
		if len(raw) > foldLimit || strings.ContainsAny(raw, "\r\n") {
			return nil, fmt.Errorf("%w: bad physical line %q", errICal, raw)
		}

		if !strings.HasPrefix(raw, " ") && !strings.HasPrefix(raw, "\t") {
			lines = append(lines, raw)

			continue
		}

		if len(lines) == 0 {
			return nil, fmt.Errorf("%w: continuation before any line", errICal)
		}

		lines[len(lines)-1] += raw[1:]
	}

	return nest(lines)
}

// nesting is the reader's open components and the closed root.
type nesting struct {
	stack []*icalComp
	root  *icalComp
}

func nest(lines []string) (*icalComp, error) {
	var state nesting

	for _, line := range lines {
		name, prop, err := contentLine(line)
		if err != nil {
			return nil, err
		}

		err = state.add(name, prop)
		if err != nil {
			return nil, err
		}
	}

	if state.root == nil || len(state.stack) > 0 {
		return nil, fmt.Errorf("%w: unclosed or missing VCALENDAR", errICal)
	}

	return state.root, nil
}

func (n *nesting) add(name string, prop icalProp) error {
	switch {
	case name == "BEGIN":
		return n.begin(prop.value)
	case len(n.stack) == 0:
		return fmt.Errorf("%w: %s outside a component", errICal, name)
	case name == "END":
		return n.end(prop.value)
	default:
		top := n.stack[len(n.stack)-1]
		top.props[name] = append(top.props[name], prop)

		return nil
	}
}

func (n *nesting) begin(name string) error {
	if len(n.stack) == 0 && n.root != nil {
		return fmt.Errorf("%w: second top-level component", errICal)
	}

	comp := &icalComp{name: name, props: map[string][]icalProp{}}

	if len(n.stack) > 0 {
		top := n.stack[len(n.stack)-1]
		top.comps = append(top.comps, comp)
	}

	n.stack = append(n.stack, comp)

	return nil
}

func (n *nesting) end(name string) error {
	if n.stack[len(n.stack)-1].name != name {
		return fmt.Errorf("%w: END:%s does not close the open component", errICal, name)
	}

	if len(n.stack) == 1 {
		n.root = n.stack[0]
	}

	n.stack = n.stack[:len(n.stack)-1]

	return nil
}

// contentLine splits `NAME;P=V;Q="W":value` (RFC 5545 3.1).
func contentLine(line string) (string, icalProp, error) {
	end := strings.IndexAny(line, ";:")
	if end <= 0 {
		return "", icalProp{}, fmt.Errorf("%w: no name in %q", errICal, line)
	}

	name, rest := line[:end], line[end:]
	prop := icalProp{params: map[string]string{}}

	for strings.HasPrefix(rest, ";") {
		key, value, after, err := param(rest[1:])
		if err != nil {
			return "", icalProp{}, fmt.Errorf("%w in %q", err, line)
		}

		prop.params[key], rest = value, after
	}

	if !strings.HasPrefix(rest, ":") {
		return "", icalProp{}, fmt.Errorf("%w: no value in %q", errICal, line)
	}

	prop.value = rest[1:]

	return name, prop, nil
}

// param reads `KEY=value` or `KEY="value"` and what follows it.
func param(text string) (string, string, string, error) {
	key, after, found := strings.Cut(text, "=")
	if !found {
		return "", "", "", fmt.Errorf("%w: parameter without value", errICal)
	}

	if strings.HasPrefix(after, `"`) {
		closing := strings.Index(after[1:], `"`)
		if closing < 0 {
			return "", "", "", fmt.Errorf("%w: unclosed quote", errICal)
		}

		return key, after[1 : closing+1], after[closing+2:], nil
	}

	stop := strings.IndexAny(after, ";:")
	if stop < 0 {
		return "", "", "", fmt.Errorf("%w: parameter without end", errICal)
	}

	return key, after[:stop], after[stop:], nil
}

// get is the raw value of the first property name.
func (c *icalComp) get(t *testing.T, name string) string {
	t.Helper()

	return c.prop(t, name).value
}

func (c *icalComp) prop(t *testing.T, name string) icalProp {
	t.Helper()

	props := c.props[name]
	if len(props) != 1 {
		t.Fatalf("%s has %d %s properties, want 1", c.name, len(props), name)
	}

	return props[0]
}

// text is the TEXT value of name, unescaped (RFC 5545 3.3.11).
func (c *icalComp) text(t *testing.T, name string) string {
	t.Helper()

	raw := c.get(t, name)

	var out strings.Builder

	for i := 0; i < len(raw); i++ {
		if raw[i] == ';' || raw[i] == ',' {
			t.Fatalf("unescaped %c in %q", raw[i], raw)
		}

		if raw[i] != '\\' {
			out.WriteByte(raw[i])

			continue
		}

		i++
		if i == len(raw) {
			t.Fatalf("dangling backslash in %q", raw)
		}

		switch raw[i] {
		case '\\', ';', ',':
			out.WriteByte(raw[i])
		case 'n', 'N':
			out.WriteByte('\n')
		default:
			t.Fatalf("bad escape \\%c in %q", raw[i], raw)
		}
	}

	return out.String()
}

// event is the calendar's one VEVENT.
func (c *icalComp) event(t *testing.T) *icalComp {
	t.Helper()

	var found []*icalComp

	for _, comp := range c.comps {
		if comp.name == "VEVENT" {
			found = append(found, comp)
		}
	}

	if len(found) != 1 {
		t.Fatalf("%s has %d VEVENT components, want 1", c.name, len(found))
	}

	return found[0]
}

const bookerEmail = "ada@example.com"

func sampleBooking() Booking {
	return Booking{
		ID:       42,
		Title:    "Intro call",
		StartAt:  time.Date(2026, 12, 7, 9, 0, 0, 0, time.UTC),
		EndAt:    time.Date(2026, 12, 7, 9, 30, 0, 0, time.UTC),
		Name:     "Ada Lovelace",
		Email:    bookerEmail,
		TimeZone: "Europe/Warsaw",
		URL:      "http://localhost:3101/b/abc123",
		MeetURL:  "https://meet.google.com/abc-defg-hij",
	}
}

var stamp = time.Date(2026, 12, 1, 8, 15, 30, 0, time.UTC) //nolint:gochecknoglobals // the tests' fixed now.

func calendar(t *testing.T, booking Booking, method Method, sequence int) *icalComp {
	t.Helper()

	text, err := buildICS(booking, method, sequence, DefaultOwnerEmail, stamp)
	if err != nil {
		t.Fatal(err)
	}

	return parseICal(t, text)
}

func TestICSParsesAsOneVCalendarWithAProductID(t *testing.T) {
	cal := calendar(t, sampleBooking(), MethodRequest, 0)

	got := []string{cal.name, cal.get(t, "VERSION"), cal.get(t, "PRODID")}
	if strings.Join(got, " ") != "VCALENDAR 2.0 -//calendex//calendex//EN" {
		t.Fatalf("calendar = %q", got)
	}
}

func TestICSRequestsTheEventWithBookingIDAndSequence(t *testing.T) {
	cal := calendar(t, sampleBooking(), MethodRequest, 3)
	event := cal.event(t)

	got := []string{cal.get(t, "METHOD"), event.get(t, "UID"), event.get(t, "SEQUENCE"), event.get(t, "STATUS")}
	if strings.Join(got, " ") != "REQUEST 42 3 CONFIRMED" {
		t.Fatalf("METHOD UID SEQUENCE STATUS = %q", got)
	}
}

func TestICSCancelsTheSameUID(t *testing.T) {
	cal := calendar(t, sampleBooking(), MethodCancel, 2)
	event := cal.event(t)

	got := []string{cal.get(t, "METHOD"), event.get(t, "UID"), event.get(t, "SEQUENCE"), event.get(t, "STATUS")}
	if strings.Join(got, " ") != "CANCEL 42 2 CANCELLED" {
		t.Fatalf("METHOD UID SEQUENCE STATUS = %q", got)
	}
}

func TestICSStampsStartEndAndCreationInUTC(t *testing.T) {
	booking := sampleBooking()
	zone, _ := time.LoadLocation("Europe/Warsaw")
	booking.StartAt = booking.StartAt.In(zone)

	event := calendar(t, booking, MethodRequest, 0).event(t)

	got := []string{event.get(t, "DTSTART"), event.get(t, "DTEND"), event.get(t, "DTSTAMP")}
	if strings.Join(got, " ") != "20261207T090000Z 20261207T093000Z 20261201T081530Z" {
		t.Fatalf("DTSTART DTEND DTSTAMP = %q", got)
	}
}

func TestICSNamesTheOwnerAsOrganizerAndInvitesTheBooker(t *testing.T) {
	event := calendar(t, sampleBooking(), MethodRequest, 0).event(t)
	attendee := event.prop(t, "ATTENDEE")

	got := []string{event.get(t, "ORGANIZER"), attendee.value, attendee.params["CN"], attendee.params["RSVP"]}
	if strings.Join(got, "|") != "mailto:owner@example.com|mailto:ada@example.com|Ada Lovelace|TRUE" {
		t.Fatalf("ORGANIZER, ATTENDEE = %q", got)
	}
}

func TestICSGivesTheMeetLinkAsLocation(t *testing.T) {
	event := calendar(t, sampleBooking(), MethodRequest, 0).event(t)

	if got := event.text(t, "LOCATION"); got != "https://meet.google.com/abc-defg-hij" {
		t.Fatalf("LOCATION = %q", got)
	}
}

func TestICSHasNoLocationWithoutAMeetLink(t *testing.T) {
	booking := sampleBooking()
	booking.MeetURL = ""

	event := calendar(t, booking, MethodRequest, 0).event(t)

	if _, ok := event.props["LOCATION"]; ok {
		t.Fatal("LOCATION present without a Meet link")
	}
}

func TestICSRefusesAnotherMethod(t *testing.T) {
	_, err := buildICS(sampleBooking(), "PUBLISH", 0, DefaultOwnerEmail, stamp)
	if !errors.Is(err, ErrMethod) || !strings.Contains(err.Error(), "PUBLISH") {
		t.Fatalf("err = %v, want ErrMethod naming PUBLISH", err)
	}
}

func TestICSEscapesAndFoldsText(t *testing.T) {
	booking := sampleBooking()
	booking.Title = "Café; planning, part 1\\2\nnext line " + strings.Repeat("ż", 60)
	booking.Name = "Ada \"Countess\"; L, \u0007"

	text, err := buildICS(booking, MethodRequest, 0, DefaultOwnerEmail, stamp)
	if err != nil {
		t.Fatal(err)
	}

	event := parseICal(t, text).event(t)

	if got := event.text(t, "SUMMARY"); got != booking.Title {
		t.Errorf("SUMMARY = %q, want %q", got, booking.Title)
	}

	if got := event.prop(t, "ATTENDEE").params["CN"]; got != "Ada Countess; L, " {
		t.Errorf("CN = %q", got)
	}

	if !strings.Contains(text, "\r\n ") {
		t.Error("the long SUMMARY was not folded")
	}
}

func TestFoldNeverCutsACharacter(t *testing.T) {
	line := "SUMMARY:" + strings.Repeat("ż", 100)

	folded := fold(line)
	for physical := range strings.SplitSeq(folded, "\r\n") {
		if len(physical) > foldLimit || !strings.HasSuffix(physical, "ż") {
			t.Fatalf("physical line %q", physical)
		}
	}

	if strings.ReplaceAll(folded, "\r\n ", "") != line {
		t.Fatal("unfolding does not give the line back")
	}
}

func TestEscapeTextTurnsCRLFIntoOneNewline(t *testing.T) {
	if got := escapeText("a\r\nb"); got != `a\nb` {
		t.Fatalf("escapeText = %q", got)
	}
}

func TestReadICalRefusesBrokenText(t *testing.T) {
	for name, text := range map[string]string{
		"no CRLF end":        "BEGIN:VCALENDAR\r\nEND:VCALENDAR",
		"bare LF":            "BEGIN:VCALENDAR\nEND:VCALENDAR\r\n",
		"long line":          "BEGIN:VCALENDAR\r\nX:" + strings.Repeat("a", 80) + "\r\nEND:VCALENDAR\r\n",
		"leading fold":       " x\r\n",
		"unclosed":           "BEGIN:VCALENDAR\r\n",
		"wrong end":          "BEGIN:VCALENDAR\r\nEND:VEVENT\r\n",
		"two roots":          "BEGIN:A\r\nEND:A\r\nBEGIN:B\r\nEND:B\r\n",
		"property outside":   "X:1\r\n",
		"no name":            ":x\r\n",
		"param without =":    "BEGIN:A\r\nX;P:1\r\nEND:A\r\n",
		"unclosed quote":     "BEGIN:A\r\nX;P=\"a:1\r\nEND:A\r\n",
		"param without stop": "BEGIN:A\r\nX;P=a\r\nEND:A\r\n",
		"no value":           "BEGIN:A\r\nX;P=\"a\"\r\nEND:A\r\n",
	} {
		t.Run(name, func(t *testing.T) {
			_, err := readICal(text)
			if !errors.Is(err, errICal) {
				t.Fatalf("readICal(%q) = %v, want errICal", text, err)
			}
		})
	}
}
