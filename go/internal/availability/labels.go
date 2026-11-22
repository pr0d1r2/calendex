package availability

import (
	"strconv"
	"time"
)

// longDate is Rails' en :long date format, "%B %d, %Y": December 04, 2026.
const longDate = "January 02, 2006"

// weekdayOptions is the rule form's select order: Monday first, each
// valued 0 Sunday .. 6 Saturday (rails availability README).
//
//nolint:gochecknoglobals // a fixed order, read only.
var weekdayOptions = []time.Weekday{
	time.Monday, time.Tuesday, time.Wednesday, time.Thursday, time.Friday, time.Saturday, time.Sunday,
}

// kindLabels name the override kinds on the page (the Rails locale's).
//
//nolint:gochecknoglobals // a fixed table, read only.
var kindLabels = map[Kind]string{Add: "Add hours", Remove: "Remove hours"}

// kindOptions is the override form's select order.
//
//nolint:gochecknoglobals // a fixed order, read only.
var kindOptions = []Kind{Add, Remove}

// minutes is a duration as the event type list shows it: "30 minutes".
func minutes(count int32) string {
	if count == 1 {
		return "1 minute"
	}

	return strconv.Itoa(int(count)) + " minutes"
}

// dayName is the English name of a stored weekday, 0 Sunday .. 6 Saturday.
func dayName(weekday int32) string { return time.Weekday(weekday).String() }

// hours is a range as both range pages show it: "09:00-17:00".
func hours(start, end string) string { return start + "-" + end }

// zoneNote is the #time-zone line: which zone the hours are in (.:V4).
func zoneNote(zone string) string { return "Times are wall-clock in " + zone + "." }

// rowID is an element id: prefix and the row's id, "rule-7".
func rowID(prefix string, id int64) string { return prefix + "-" + strconv.FormatInt(id, 10) }

// rowPath is a row's path under its list: "/admin/availability/7".
func rowPath(list string, id int64) string { return list + "/" + strconv.FormatInt(id, 10) }
