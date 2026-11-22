package availability

import (
	"errors"
	"math"
	"net/http"
	"slices"
	"strconv"
	"strings"
	"time"
)

// The refusal words, Rails' en locale's, after the field's label: a
// refused save lists them in #errors (rails availability README).
const (
	blank       = "can't be blank"
	notANumber  = "is not a number"
	notInteger  = "must be an integer"
	tooLarge    = "must be less than or equal to 2147483647"
	notIncluded = "is not included in the list"
	afterStart  = "must be after the start time"
	overlap     = "overlaps another range"
)

// unbounded is an integer field's max when only its min is checked.
const unbounded = math.MaxInt32

// clockLayouts are the times a time field may send: HH:MM, or with
// seconds as some browsers send them.
//
//nolint:gochecknoglobals // fixed layouts, read only.
var clockLayouts = []string{"15:04", "15:04:05"}

// falseValues are the texts Rails' boolean type reads as false; any other
// non-blank text is true.
//
//nolint:gochecknoglobals // a fixed table, read only.
var falseValues = []string{"0", "f", "F", "false", "FALSE", "off", "OFF"}

// refusals collects a form's full error messages in the order found.
type refusals []string

func (e *refusals) add(label, message string) { *e = append(*e, label+" "+message) }

// integer reads raw, the field labelled label, as a whole number from
// lowest to highest (unbounded: no top); a refusal is added otherwise.
func (e *refusals) integer(label, raw string, lowest, highest int64) int32 {
	value, refusal := whole(raw)
	if refusal == "" {
		refusal = outside(value, lowest, highest)
	}

	if refusal != "" {
		e.add(label, refusal)

		return 0
	}

	return int32(value) //nolint:gosec // outside kept value within lowest..highest, inside int32.
}

// whole is raw as a whole number, or why it is not one. Out of int64's
// range ParseInt says ErrRange and clamps: a whole number still, which
// the bounds then refuse.
func whole(raw string) (int64, string) {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return 0, blank
	}

	value, err := strconv.ParseInt(raw, 10, 64)
	if err == nil || errors.Is(err, strconv.ErrRange) {
		return value, ""
	}

	_, err = strconv.ParseFloat(raw, 64)
	if err == nil {
		return 0, notInteger
	}

	return 0, notANumber
}

// outside is why value is not within lowest..highest, "" when it is;
// an unbounded field's top is int32's, as the column's.
func outside(value, lowest, highest int64) string {
	switch {
	case highest == unbounded && value < lowest:
		return "must be greater than or equal to " + strconv.FormatInt(lowest, 10)
	case value > highest && highest == unbounded:
		return tooLarge
	case value < lowest || value > highest:
		return "must be in " + strconv.FormatInt(lowest, 10) + ".." + strconv.FormatInt(highest, 10)
	default:
		return ""
	}
}

// boolean reads raw as Rails' boolean type does; blank is refused, as
// `inclusion: [true, false]` refuses nil.
func (e *refusals) boolean(label, raw string) bool {
	if raw == "" {
		e.add(label, notIncluded)

		return false
	}

	return !slices.Contains(falseValues, raw)
}

// present refuses a blank raw.
func (e *refusals) present(label, raw string) {
	if strings.TrimSpace(raw) == "" {
		e.add(label, blank)
	}
}

// clock reads raw as a wall-clock time of day, "" refused as blank: a
// time that is not one (25:00) is blank, as Rails casts it to nil.
func (e *refusals) clock(label, raw string) (time.Time, bool) {
	for _, layout := range clockLayouts {
		value, err := time.Parse(layout, strings.TrimSpace(raw))
		if err == nil {
			return value, true
		}
	}

	e.add(label, blank)

	return time.Time{}, false
}

// timeRange reads a [start, end) wall-clock range within one day, as the
// "HH:MM:SS" text PostgreSQL casts to time; end must be after start.
func (e *refusals) timeRange(startRaw, endRaw string) (string, string) {
	start, startOK := e.clock("From", startRaw)
	end, endOK := e.clock("To", endRaw)

	if startOK && endOK && !end.After(start) {
		e.add("To", afterStart)
	}

	return start.Format(time.TimeOnly), end.Format(time.TimeOnly)
}

// date reads raw as a YYYY-MM-DD calendar date, at midnight UTC; a date
// that is not one is blank, as Rails casts it to nil.
func (e *refusals) date(label, raw string) time.Time {
	value, err := time.Parse(time.DateOnly, strings.TrimSpace(raw))
	if err != nil {
		e.add(label, blank)
	}

	return value
}

// scoped is the request's form fields under scope, as Rails reads
// scope[field]: the last value of each, as Rack keeps; false when the
// form holds none, which Rails' params.expect answers with 400.
func scoped(r *http.Request, scope string) (map[string]string, bool) {
	_ = r.ParseForm() // a body that does not parse holds no fields: 400 below.

	fields := map[string]string{}

	for key, values := range r.PostForm {
		name, inScope := strings.CutPrefix(key, scope+"[")
		if name, closed := strings.CutSuffix(name, "]"); inScope && closed && len(values) > 0 {
			fields[name] = values[len(values)-1]
		}
	}

	return fields, len(fields) > 0
}
