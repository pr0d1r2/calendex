package booking

import (
	"calendex/internal/availability"
	"encoding/json"
	"net/http"
	"net/url"
	"regexp"
	"strings"
	"time"
	"unicode/utf8"
)

// maxLength is the most characters a name or email may have (rails
// Booking::Request).
const maxLength = 255

// emailPattern is Ruby's URI::MailTo::EMAIL_REGEXP, the reading's
// standard address pattern (rails booking README).
var emailPattern = regexp.MustCompile(`\A[a-zA-Z0-9.!#$%&'*+/=?^_` + "`" +
	`{|}~-]+@[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?(?:\.[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)*\z`)

// The refusals, Rails' en messages and attribute names in its validation
// order (rails Booking::Request).
const (
	nameBlank    = "Name can't be blank"
	nameTooLong  = "Name is too long (maximum is 255 characters)"
	emailInvalid = "Email is invalid"
	emailTooLong = "Email is too long (maximum is 255 characters)"
	startInvalid = "Start time is invalid"
	zoneInvalid  = "Zone is invalid"
	answerAbsent = " needs an answer"
)

// answersPrefix opens a question's field name, `answers[<key>]` (root §I).
const answersPrefix = "answers["

// request is the fields of a booking POST (root §I): `start_at` ISO 8601,
// `tz`, `name`, `email` and `answers[<q>]`, as sent. Invalid means 422;
// whether the slot is free is asked after (booking:V2).
type request struct {
	StartAt string
	TZ      string
	Name    string
	Email   string
	Answers map[string]string
}

// readRequest is the POST's fields; a field sent twice takes its last
// value, as Rack does.
func readRequest(r *http.Request) request {
	_ = r.ParseForm() // a body that does not parse leaves the fields blank, refused below.
	form := r.PostForm

	req := request{
		StartAt: last(form, "start_at"), TZ: last(form, "tz"),
		Name: last(form, "name"), Email: last(form, "email"),
		Answers: map[string]string{},
	}

	for field, values := range form {
		key, ok := strings.CutPrefix(field, answersPrefix)
		if key, closed := strings.CutSuffix(key, "]"); ok && closed {
			req.Answers[key] = values[len(values)-1]
		}
	}

	return req
}

// last is the field's last value, "" when it was not sent.
func last(form url.Values, field string) string {
	values := form[field]
	if len(values) == 0 {
		return ""
	}

	return values[len(values)-1]
}

// trim is a field without its surrounding whitespace, as stored.
func trim(value string) string { return strings.TrimSpace(value) }

// startTime is the UTC start, false when start_at is not ISO 8601 (any
// offset, read as UTC).
func startTime(value string) (time.Time, bool) {
	start, err := time.Parse(time.RFC3339Nano, value)

	return start.UTC(), err == nil
}

// zoneNamed is the zone a tz names (Area/City, or UTC), false for an
// unknown one; "" and "Local" name none.
func zoneNamed(name string) (*time.Location, bool) {
	if name == "" || name == "Local" {
		return nil, false
	}

	zone, err := time.LoadLocation(name)

	return zone, err == nil
}

// refusals are why the request is invalid, in Rails' order; none when
// it is valid for those questions.
func (q request) refusals(questions []availability.Question) []string {
	var errs []string

	add := func(failed bool, message string) {
		if failed {
			errs = append(errs, message)
		}
	}

	add(strings.TrimSpace(q.Name) == "", nameBlank)
	add(utf8.RuneCountInString(q.Name) > maxLength, nameTooLong)
	add(!emailPattern.MatchString(q.Email), emailInvalid)
	add(utf8.RuneCountInString(q.Email) > maxLength, emailTooLong)

	_, ok := startTime(q.StartAt)
	add(!ok, startInvalid)

	_, ok = zoneNamed(q.TZ)
	add(!ok, zoneInvalid)

	for _, question := range questions {
		add(question.Required && q.answer(question) == "", question.Label+answerAbsent)
	}

	return errs
}

// answer is the trimmed answer to a question, "" when there is none.
func (q request) answer(question availability.Question) string {
	return strings.TrimSpace(q.Answers[question.Key])
}

// answersJSON is the answers column: only the offering's question keys,
// trimmed, blank ones dropped (rails booking README).
func (q request) answersJSON(questions []availability.Question) []byte {
	known := map[string]string{}

	for _, question := range questions {
		if answer := q.answer(question); answer != "" {
			known[question.Key] = answer
		}
	}

	body, _ := json.Marshal(known) //nolint:errchkjson // a map of strings always marshals.

	return body
}
