package slots

import (
	"calendex/internal/availability"
	"errors"
	"slices"
	"time"
)

// ErrZone is a Query without the owner's or the booker's zone.
var ErrZone = errors.New("slots: zone is missing")

// dateSpan is how many owner dates are looked at either side of the booker's
// range: zone offsets differ by at most 26 hours.
const dateSpan = 2

// Interval is a busy time range in UTC, end exclusive, that no padded
// slot may overlap.
type Interval struct {
	Start time.Time
	End   time.Time
}

// Range is the booker's local dates, both ends included, each a
// calendar date held as midnight UTC (read its Date, as
// availability.Override.Date).
type Range struct {
	First time.Time
	Last  time.Time
}

// Query is the inputs of Compute (slots §I fn, rails slots README):
//   - Offering: the event type's duration, buffers, min notice, horizon;
//   - Schedule: the owner's zone, weekly ranges and date overrides;
//   - Busy: Google's busy intervals as they come, and each active
//     booking padded by its own buffers (root V2);
//   - Now: the clock, an input, never read;
//   - Range: local dates in TZ, both ends included;
//   - TZ: the booker's zone.
type Query struct {
	Offering availability.Offering
	Schedule availability.Schedule
	Busy     []Interval
	Now      time.Time
	Range    Range
	TZ       *time.Location
}

// Compute is the free slot starts of the query, UTC, ascending (.:V3,
// .:V4): no DB, no HTTP, no clock. A missing zone is ErrZone, a range
// time that is not "HH:MM" ErrClock.
func Compute(query Query) ([]time.Time, error) {
	if query.Schedule.TimeZone == nil || query.TZ == nil {
		return nil, ErrZone
	}

	h, err := newHours(query.Schedule)
	if err != nil {
		return nil, err
	}

	return computation{query: query, hours: h}.starts(), nil
}

// computation is one Compute run. Candidates sit on a wall-clock grid in
// the owner's zone (hours.candidates); each becomes UTC (hours.instant),
// then min notice and busy are checked in UTC.
type computation struct {
	query Query
	hours hours
}

// starts is the free slot starts on the booker's dates.
func (c computation) starts() []time.Time {
	first := civil(c.query.Range.First)
	last := civil(c.query.Range.Last)
	today := c.hours.today(c.query.Now)

	from := latest(first.AddDate(0, 0, -dateSpan), today)
	to := earliest(last.AddDate(0, 0, dateSpan), today.AddDate(0, 0, c.query.Offering.HorizonDays))

	starts := []time.Time{}

	for date := from; !date.After(to); date = date.AddDate(0, 0, 1) {
		for _, start := range c.day(date) {
			local := civil(start.In(c.query.TZ))
			if !local.Before(first) && !local.After(last) {
				starts = append(starts, start)
			}
		}
	}

	return starts
}

// day is the free UTC starts of the owner's date.
func (c computation) day(date time.Time) []time.Time {
	var starts []time.Time

	for _, minute := range c.hours.candidates(date, c.query.Offering.DurationMin) {
		if start, ok := c.hours.instant(date, minute); ok && c.free(start) {
			starts = append(starts, start.UTC())
		}
	}

	return starts
}

// free is whether the start honours min notice and its padded slot
// overlaps no busy interval; touching is free.
func (c computation) free(start time.Time) bool {
	offering := c.query.Offering
	notice := c.query.Now.Add(minutesOf(offering.MinNoticeMin))

	if start.Before(notice) {
		return false
	}

	from := start.Add(-minutesOf(offering.BufferBeforeMin))
	to := start.Add(minutesOf(offering.DurationMin + offering.BufferAfterMin))

	return !slices.ContainsFunc(c.query.Busy, func(busy Interval) bool {
		return from.Before(busy.End) && busy.Start.Before(to)
	})
}

func minutesOf(n int) time.Duration { return time.Duration(n) * time.Minute }

func latest(a, b time.Time) time.Time {
	if a.After(b) {
		return a
	}

	return b
}

func earliest(a, b time.Time) time.Time {
	if a.Before(b) {
		return a
	}

	return b
}
