package booking

import (
	"calendex/internal/availability"
	"calendex/internal/web"
	"net/http"
	"net/http/httptest"
	"net/url"
	"slices"
	"strings"
	"testing"
	"time"
)

// valid is a booking request with every field right.
func valid() request {
	return request{
		StartAt: mondayNine, TZ: warsawName, Name: adaName, Email: adaEmail,
		Answers: map[string]string{},
	}
}

func TestAValidRequestHasNoRefusals(t *testing.T) {
	t.Parallel()

	if errs := valid().refusals(nil); len(errs) != 0 {
		t.Fatalf("refusals = %v; want none", errs)
	}
}

func TestEachInvalidFieldIsRefusedInRailsWordsAndOrder(t *testing.T) {
	t.Parallel()

	req := request{StartAt: "monday", TZ: "Mars/Olympus", Name: "  ", Email: "not-an-email"}
	questions := []availability.Question{
		{Key: topicKey, Label: topicLabel, Required: true}, {Key: notesKey, Label: notesLabel},
	}

	want := []string{nameBlank, emailInvalid, startInvalid, zoneInvalid, "Topic needs an answer"}
	if errs := req.refusals(questions); !slices.Equal(errs, want) {
		t.Fatalf("refusals = %q; want %q", errs, want)
	}
}

func TestANameOrEmailOver255CharactersIsRefused(t *testing.T) {
	t.Parallel()

	req := valid()
	req.Name = strings.Repeat("ą", 256)
	req.Email = strings.Repeat("a", 244) + "@example.com"

	if errs := req.refusals(nil); !slices.Equal(errs, []string{nameTooLong, emailTooLong}) {
		t.Fatalf("refusals = %q; want both too long", errs)
	}

	req.Name = strings.Repeat("ą", 255)
	if errs := req.refusals(nil); slices.Contains(errs, nameTooLong) {
		t.Fatal("255 characters refused; the limit counts characters, not bytes")
	}
}

func TestTheEmailIsMatchedAsSentBeforeTrimming(t *testing.T) {
	t.Parallel()

	cases := []struct {
		email string
		ok    bool
	}{
		{adaEmail, true},
		{"a.b+c@sub.example.org", true},
		{"ada@localhost", true},
		{" " + adaEmail, false},
		{"ada@", false},
		{"@example.com", false},
		{"ada@-example.com", false},
		{"", false},
	}

	for _, c := range cases {
		req := valid()
		req.Email = c.email

		if refused := slices.Contains(req.refusals(nil), emailInvalid); refused == c.ok {
			t.Errorf("email %q refused = %v; want %v (URI::MailTo::EMAIL_REGEXP)", c.email, refused, !c.ok)
		}
	}
}

func TestStartAtIsISO8601AtAnyOffsetReadAsUTC(t *testing.T) {
	t.Parallel()

	for value, want := range map[string]time.Time{
		mondayNine:                  at(9, 0),
		"2026-12-07T09:00:00+01:00": at(9, 0),
		"2026-12-07T08:00:00.000Z":  at(9, 0),
	} {
		got, ok := startTime(value)
		if !ok || !got.Equal(want) || got.Location() != time.UTC {
			t.Errorf("startTime(%q) = %v, %v; want %v UTC", value, got, ok, want)
		}
	}

	for _, value := range []string{"", "2026-12-07", "2026-12-07 08:00", "tomorrow"} {
		if _, ok := startTime(value); ok {
			t.Errorf("startTime(%q) is valid; want refused", value)
		}
	}
}

func TestZoneNamedKeepsIANAZonesAndUTCOnly(t *testing.T) {
	t.Parallel()

	for _, name := range []string{warsawName, "America/New_York", utcName} {
		if zone, ok := zoneNamed(name); !ok || zone.String() != name {
			t.Errorf("zoneNamed(%q) = %v, %v; want the zone", name, zone, ok)
		}
	}

	for _, name := range []string{"", "Local", "Mars/Olympus", "../etc/passwd"} {
		if _, ok := zoneNamed(name); ok {
			t.Errorf("zoneNamed(%q) is a zone; want refused", name)
		}
	}
}

func TestOnlyTheOfferingsAnswersAreKeptTrimmedBlankOnesDropped(t *testing.T) {
	t.Parallel()

	req := valid()
	req.Answers = map[string]string{topicKey: "  Go  ", notesKey: "   ", "extra": "dropped"}
	questions := []availability.Question{{Key: topicKey, Label: topicLabel}, {Key: notesKey, Label: notesLabel}}

	if got := string(req.answersJSON(questions)); got != `{"topic":"Go"}` {
		t.Fatalf("answersJSON = %s; want only the trimmed topic", got)
	}

	if got := string(valid().answersJSON(nil)); got != `{}` {
		t.Fatalf("answersJSON without questions = %s; want {}", got)
	}
}

func TestReadRequestTakesEachFieldsLastValueAndTheAnswers(t *testing.T) {
	t.Parallel()

	form := url.Values{
		startField: {"x", mondayNine}, "tz": {utcName}, "name": {shortName}, "email": {adaEmail},
		"answers[topic]": {"first", "Go"}, "answers[open": {"no"}, "other": {"no"},
	}
	body := strings.NewReader(form.Encode())
	r := httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/intro-30/bookings", body)
	r.Header.Set("Content-Type", "application/x-www-form-urlencoded")

	got := readRequest(web.NetRequest(r))
	if got.StartAt != mondayNine || got.TZ != utcName || got.Name != shortName ||
		got.Email != adaEmail || len(got.Answers) != 1 || got.Answers[topicKey] != "Go" {
		t.Fatalf("readRequest = %+v", got)
	}
}

func TestReadRequestOfNothingIsBlank(t *testing.T) {
	t.Parallel()

	r := httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/intro-30/bookings", nil)

	got := readRequest(web.NetRequest(r))
	if got.StartAt != "" || got.Name != "" || len(got.Answers) != 0 {
		t.Fatalf("readRequest(empty) = %+v; want blank", got)
	}
}

func TestTrimDropsSurroundingWhitespace(t *testing.T) {
	t.Parallel()

	if got := trim("  Ada \n"); got != shortName {
		t.Fatalf("trim = %q", got)
	}
}
