package slots

import (
	"calendex/internal/availability"
	"errors"
	"slices"
	"testing"
	"time"
)

func warsawHours(t *testing.T, schedule availability.Schedule) hours {
	t.Helper()

	schedule.TimeZone = zone(t, warsaw)

	h, err := newHours(schedule)
	if err != nil {
		t.Fatal(err)
	}

	return h
}

func TestNewHoursRefusesAnOverrideThatIsNotAClock(t *testing.T) {
	t.Parallel()

	overrides := []availability.Override{{StartTime: "9", EndTime: at1000, Kind: availability.Add}}

	_, err := newHours(availability.Schedule{Overrides: overrides})
	if !errors.Is(err, ErrClock) {
		t.Errorf("got %v, want ErrClock", err)
	}
}

func TestCivilKeepsTheWrittenDate(t *testing.T) {
	t.Parallel()

	late := time.Date(2026, 1, 5, 23, 30, 0, 0, zone(t, "Pacific/Auckland"))
	if got := civil(late); got != time.Date(2026, 1, 5, 0, 0, 0, 0, time.UTC) {
		t.Errorf("got %v", got)
	}
}

func TestHoursTodayIsTheOwnersDate(t *testing.T) {
	t.Parallel()

	h := warsawHours(t, availability.Schedule{})
	if got := h.today(time.Date(2026, 1, 4, 23, 30, 0, 0, time.UTC)); got != date(t, "2026-01-05") {
		t.Errorf("got %v", got)
	}
}

func TestHoursSpansMergeAscending(t *testing.T) {
	t.Parallel()

	h := warsawHours(t, availability.Schedule{
		Weekly: []availability.Weekly{
			{Weekday: time.Monday, StartTime: "14:00", EndTime: "15:00"},
			{Weekday: time.Monday, StartTime: at0900, EndTime: at1000},
			{Weekday: time.Tuesday, StartTime: at0900, EndTime: "17:00"},
		},
		Overrides: []availability.Override{
			{Date: date(t, "2026-01-05"), StartTime: at1000, EndTime: "11:00", Kind: availability.Add},
			{Date: date(t, "2026-01-05"), StartTime: "09:30", EndTime: "09:45", Kind: availability.Remove},
		},
	})

	want := []span{{from: 540, to: 660}, {from: 840, to: 900}}
	if got := h.spans(date(t, "2026-01-05")); !slices.Equal(got, want) {
		t.Errorf("got %v, want %v", got, want)
	}

	if got := h.candidates(date(t, "2026-01-05"), 30); !slices.Equal(got, []int{540, 600, 630, 840, 870}) {
		t.Errorf("got %v", got)
	}
}

func TestHoursInstant(t *testing.T) {
	t.Parallel()

	h := warsawHours(t, availability.Schedule{})
	spring := date(t, "2026-03-29")
	fall := date(t, "2026-10-25")

	cases := []struct {
		name   string
		date   time.Time
		minute int
		want   time.Time
		ok     bool
	}{
		{"winter", date(t, "2026-01-05"), 540, time.Date(2026, 1, 5, 8, 0, 0, 0, time.UTC), true},
		{"before the gap", spring, 90, time.Date(2026, 3, 29, 0, 30, 0, 0, time.UTC), true},
		{"in the gap", spring, 150, time.Time{}, false},
		{"after the gap", spring, 180, time.Date(2026, 3, 29, 1, 0, 0, 0, time.UTC), true},
		{"repeated hour, first occurrence", fall, 150, time.Date(2026, 10, 25, 0, 30, 0, 0, time.UTC), true},
		{"after the repeat", fall, 180, time.Date(2026, 10, 25, 2, 0, 0, 0, time.UTC), true},
	}

	for _, c := range cases {
		got, ok := h.instant(c.date, c.minute)
		if ok != c.ok || !got.Equal(c.want) {
			t.Errorf("%s: got %v %v, want %v %v", c.name, got, ok, c.want, c.ok)
		}
	}
}
