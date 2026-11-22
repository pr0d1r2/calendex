package slots

import (
	"calendex/internal/availability"
	"cmp"
	"slices"
	"time"
)

// reach is how far either side of a wall-clock time the zone's offsets
// are probed: no zone changes offset twice within it (.:V4).
const reach = 26 * time.Hour

// hours is the owner's hours from an availability.Schedule (.:V3) as
// minutes of the local day in the owner's zone. Wall-clock arithmetic
// stays here; only instant turns a wall-clock time into UTC (.:V4).
// A date is a local calendar date held as midnight UTC (civil).
type hours struct {
	zone    *time.Location
	weekly  map[time.Weekday][]span
	added   map[time.Time][]span
	removed map[time.Time][]span
}

// newHours is the hours of the schedule; a time that is not "HH:MM" is
// ErrClock.
func newHours(schedule availability.Schedule) (hours, error) {
	h := hours{
		zone:    schedule.TimeZone,
		weekly:  map[time.Weekday][]span{},
		added:   map[time.Time][]span{},
		removed: map[time.Time][]span{},
	}

	for _, weekly := range schedule.Weekly {
		s, err := spanOf(weekly.StartTime, weekly.EndTime)
		if err != nil {
			return hours{}, err
		}

		h.weekly[weekly.Weekday] = append(h.weekly[weekly.Weekday], s)
	}

	for _, override := range schedule.Overrides {
		s, err := spanOf(override.StartTime, override.EndTime)
		if err != nil {
			return hours{}, err
		}

		kinds := h.added
		if override.Kind == availability.Remove {
			kinds = h.removed
		}

		date := civil(override.Date)
		kinds[date] = append(kinds[date], s)
	}

	return h, nil
}

// civil is the calendar date of t, as written, at midnight UTC.
func civil(t time.Time) time.Time {
	year, month, day := t.Date()

	return time.Date(year, month, day, 0, 0, 0, 0, time.UTC)
}

// today is the owner's local date at now.
func (h hours) today(now time.Time) time.Time { return civil(now.In(h.zone)) }

// candidates is the wall-clock slot starts of the date, in minutes: on
// the grid of each open span, minus every one a removed override
// overlaps.
func (h hours) candidates(date time.Time, length int) []int {
	closed := h.removed[date]

	var starts []int

	for _, open := range h.spans(date) {
		for _, minute := range open.grid(length) {
			if !slices.ContainsFunc(closed, func(s span) bool { return s.overlaps(minute, minute+length) }) {
				starts = append(starts, minute)
			}
		}
	}

	return starts
}

// spans is the open spans of the date, ascending: its weekday's ranges
// and its added overrides, overlapping or touching ones merged into one.
func (h hours) spans(date time.Time) []span {
	all := slices.Concat(h.weekly[date.Weekday()], h.added[date])
	slices.SortFunc(all, func(a, b span) int { return cmp.Compare(a.from, b.from) })

	var merged []span

	for _, s := range all {
		last := len(merged) - 1
		if last >= 0 && merged[last].reaches(s) {
			merged[last] = merged[last].join(s)
		} else {
			merged = append(merged, s)
		}
	}

	return merged
}

// instant is the UTC time of the wall-clock minute on the date: false
// when the zone skips it (spring-forward), the first occurrence, the
// larger offset, when it repeats (fall-back).
func (h hours) instant(date time.Time, minute int) (time.Time, bool) {
	wall := date.Add(time.Duration(minute) * time.Minute)

	var (
		first  time.Time
		offset int
		found  bool
	)

	for _, probe := range []time.Time{wall.Add(-reach), wall, wall.Add(reach)} {
		_, guess := probe.In(h.zone).Zone()
		at := wall.Add(-time.Duration(guess) * time.Second)

		if _, actual := at.In(h.zone).Zone(); actual == guess && (!found || guess > offset) {
			first, offset, found = at, guess, true
		}
	}

	return first, found
}
