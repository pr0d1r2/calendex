package booking

import (
	"calendex/internal/calendar"
	"testing"
	"time"
)

func TestWeekOfHoldsTheStartsOfTheSevenDatesGoogleUp(t *testing.T) {
	w := newWorld(t)

	week, err := w.b.weekOf(t.Context(), openings{offering: w.offering, zone: warsaw(t)}, monday)
	if err != nil || week.googleDown || len(week.starts) != 5*16 || !week.starts[0].Equal(at(9, 0)) {
		t.Fatalf("weekOf = %d starts from %v, down %v, %v; want 80 from 09:00 Monday", len(week.starts),
			week.starts, week.googleDown, err)
	}
}

func TestWeekOfKeepsTheSlotsWithoutGoogleBusyAndSaysSo(t *testing.T) {
	w := newWorld(t)
	w.cal.busy = []calendar.Interval{{Start: at(9, 0), End: at(17, 0)}}
	w.cal.err = errGoogle

	week, err := w.b.weekOf(t.Context(), openings{offering: w.offering, zone: warsaw(t)}, monday)
	if err != nil || !week.googleDown || len(week.starts) != 80 {
		t.Fatalf("weekOf with Google failing = %d starts, down %v, %v; want 80, down (.:V5)",
			len(week.starts), week.googleDown, err)
	}
}

func TestWeekOfReportsAnyOtherError(t *testing.T) {
	w := newWorld(t)
	w.cal.err = errBoom

	_, err := w.b.weekOf(t.Context(), openings{offering: w.offering, zone: warsaw(t)}, monday)
	if err == nil {
		t.Fatal("weekOf with the calendar failing otherwise = nil error")
	}
}

func TestFirstOfReadsAYYYYMMDDWeek(t *testing.T) {
	t.Parallel()

	if got := firstOf("2026-12-09", warsaw(t), testNow); !got.Equal(time.Date(2026, 12, 9, 0, 0, 0, 0, time.UTC)) {
		t.Fatalf("firstOf(2026-12-09) = %v", got)
	}
}

func TestFirstOfFallsBackToTodayInTheZone(t *testing.T) {
	t.Parallel()

	// 23:30 UTC on 1 December is already 2 December in Warsaw.
	late := time.Date(2026, 12, 1, 23, 30, 0, 0, time.UTC)

	for _, param := range []string{"", "next", "2026-13-01", "20261207"} {
		if got := firstOf(param, warsaw(t), late); !got.Equal(time.Date(2026, 12, 2, 0, 0, 0, 0, time.UTC)) {
			t.Errorf("firstOf(%q) = %v; want 2 December, today in Warsaw", param, got)
		}
	}

	if got := firstOf("", time.UTC, late); !got.Equal(time.Date(2026, 12, 1, 0, 0, 0, 0, time.UTC)) {
		t.Errorf("firstOf in UTC = %v; want 1 December", got)
	}
}

func TestDaysListsEveryDateEmptyOnesTooWithLocalStarts(t *testing.T) {
	t.Parallel()

	zone := warsaw(t)
	week := week{zone: zone, first: monday, starts: []time.Time{at(9, 0), at(9, 30), at(9, 0).AddDate(0, 0, 2)}}

	days := week.days()
	if len(days) != 7 || !days[6].date.Equal(monday.AddDate(0, 0, 6)) {
		t.Fatalf("days = %+v; want 7 dates from Monday", days)
	}

	if len(days[0].starts) != 2 || days[0].starts[0].Location() != zone || len(days[1].starts) != 0 ||
		len(days[2].starts) != 1 {
		t.Fatalf("days = %+v; want 2 starts Monday, none Tuesday, 1 Wednesday, local", days)
	}
}

func TestDaysGroupsTheDatesInTheBookerZone(t *testing.T) {
	t.Parallel()

	// 08:00 UTC Monday is 03:00 Monday in New York; 02:00 UTC is Sunday there.
	ny, _ := time.LoadLocation("America/New_York")
	week := week{zone: ny, first: monday, starts: []time.Time{at(9, 0), time.Date(2026, 12, 8, 2, 0, 0, 0, time.UTC)}}

	days := week.days()
	if len(days[0].starts) != 2 || days[0].starts[1].Hour() != 21 {
		t.Fatalf("days in New York = %+v; want both on Monday local", days)
	}
}

func TestTheWeeksAroundKeepTheZone(t *testing.T) {
	t.Parallel()

	week := week{zone: warsaw(t), first: monday}

	if got := week.previous(); got != "?tz=Europe%2FWarsaw&week=2026-11-30" {
		t.Errorf("previous = %s", got)
	}

	if got := week.following(); got != "?tz=Europe%2FWarsaw&week=2026-12-14" {
		t.Errorf("following = %s", got)
	}
}
