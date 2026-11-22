package slots

import (
	"errors"
	"fmt"
	"strconv"
	"strings"
)

// ErrClock is a weekly range or override time that is not "HH:MM"
// (rails slots README: times are "HH:MM", wall-clock).
var ErrClock = errors.New("slots: time is not HH:MM")

// span is a [from, to) range of minutes of the owner's local day: a
// weekly range or an override, wall-clock (.:V3, .:V4).
type span struct {
	from int
	to   int
}

// spanOf is the span from start to end, each "HH:MM".
func spanOf(start, end string) (span, error) {
	from, err := minutes(start)
	if err != nil {
		return span{}, err
	}

	to, err := minutes(end)
	if err != nil {
		return span{}, err
	}

	return span{from: from, to: to}, nil
}

// minutes is the minute of the day of "HH:MM".
func minutes(clock string) (int, error) {
	hours, mins, found := strings.Cut(clock, ":")
	if !found {
		return 0, fmt.Errorf("%w: %q", ErrClock, clock)
	}

	h, err := strconv.Atoi(hours)
	if err != nil {
		return 0, fmt.Errorf("%w: %q", ErrClock, clock)
	}

	m, err := strconv.Atoi(mins)
	if err != nil {
		return 0, fmt.Errorf("%w: %q", ErrClock, clock)
	}

	const perHour = 60

	return h*perHour + m, nil
}

// reaches is whether other, starting no earlier, overlaps or touches s.
func (s span) reaches(other span) bool { return other.from <= s.to }

// join is s stretched over other, which it reaches.
func (s span) join(other span) span { return span{from: s.from, to: max(s.to, other.to)} }

// overlaps is whether [start, finish) overlaps s; touching ends do not.
func (s span) overlaps(start, finish int) bool { return start < s.to && s.from < finish }

// grid is the slot starts on s's grid: one per length from its start,
// each ending by its end. A length below one minute has no grid.
func (s span) grid(length int) []int {
	var starts []int
	if length < 1 {
		return starts
	}

	for minute := s.from; minute+length <= s.to; minute += length {
		starts = append(starts, minute)
	}

	return starts
}
