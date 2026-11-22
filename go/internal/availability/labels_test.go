package availability

import (
	"testing"
	"time"
)

func TestMinutesCountsInEnglish(t *testing.T) {
	t.Parallel()

	if minutes(1) != "1 minute" || minutes(30) != "30 minutes" {
		t.Fatalf("minutes() = %q, %q", minutes(1), minutes(30))
	}
}

// rails availability README: weekday 0 Sunday .. 6 Saturday.
func TestDayNameCountsFromSunday(t *testing.T) {
	t.Parallel()

	if dayName(0) != "Sunday" || dayName(6) != "Saturday" {
		t.Fatalf("dayName(0), dayName(6) = %q, %q", dayName(0), dayName(6))
	}
}

func TestWeekdayOptionsStartOnMonday(t *testing.T) {
	t.Parallel()

	if len(weekdayOptions) != 7 || weekdayOptions[0] != time.Monday || weekdayOptions[6] != time.Sunday {
		t.Fatalf("weekdayOptions = %v; want Monday .. Sunday", weekdayOptions)
	}
}

func TestLongDateIsRailsLongFormat(t *testing.T) {
	t.Parallel()

	if got := time.Date(2026, 12, 4, 0, 0, 0, 0, time.UTC).Format(longDate); got != "December 04, 2026" {
		t.Fatalf("long date = %q; want December 04, 2026", got)
	}
}

func TestHoursZoneNoteAndRowNames(t *testing.T) {
	t.Parallel()

	got := [4]string{
		hours(at0900, "17:00"), zoneNote(warsaw), rowID("rule", 7), rowPath(rulesPath, 7),
	}
	want := [4]string{
		"09:00-17:00", "Times are wall-clock in Europe/Warsaw.", "rule-7", "/admin/availability/7",
	}

	if got != want {
		t.Fatalf("got %q; want %q", got, want)
	}
}

func TestKindLabelsNameBothKinds(t *testing.T) {
	t.Parallel()

	if kindLabels[Add] != "Add hours" || kindLabels[Remove] != "Remove hours" || len(kindOptions) != 2 {
		t.Fatalf("kindLabels = %v, kindOptions = %v", kindLabels, kindOptions)
	}
}
