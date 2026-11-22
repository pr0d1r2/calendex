package booking

import (
	"calendex/internal/calendar"
	"errors"
	"slices"
	"testing"
	"time"
)

// mondayStarts are the free starts of Monday 7 December in Warsaw.
func mondayStarts(t *testing.T, w *world, o openings) []time.Time {
	t.Helper()

	starts, down, err := w.b.starts(t.Context(), o, monday, monday)
	if err != nil || down {
		t.Fatalf("starts = %v, down %v, %v", starts, down, err)
	}

	return starts
}

func TestStartsOfferTheOwnerHoursOnTheDurationGrid(t *testing.T) {
	w := newWorld(t)

	starts := mondayStarts(t, w, openings{offering: w.offering, zone: warsaw(t)})
	if len(starts) != 16 || !starts[0].Equal(at(9, 0)) || !starts[15].Equal(at(16, 30)) {
		t.Fatalf("starts = %v; want 09:00 to 16:30 every 30 minutes", starts)
	}
}

func TestStartsLeaveOutAnActiveBookingPaddedByItsOwnBuffers(t *testing.T) {
	w := newWorld(t)
	padded := w.eventType("padded", "Padded", 30, 30, `[]`)
	w.insert(padded, at(11, 0), "a@example.com") // keeps 10:30-12:00 free of others.

	starts := mondayStarts(t, w, openings{offering: w.offering, zone: warsaw(t)})
	for _, gone := range []time.Time{at(10, 30), at(11, 0), at(11, 30)} {
		if slices.ContainsFunc(starts, gone.Equal) {
			t.Errorf("starts hold %v inside the padded booking (.:V2)", gone)
		}
	}

	if !slices.ContainsFunc(starts, at(10, 0).Equal) || !slices.ContainsFunc(starts, at(12, 0).Equal) {
		t.Errorf("starts = %v; want 10:00 and 12:00, which touch it", starts)
	}
}

func TestStartsOfferTheSlotOfACancelledBooking(t *testing.T) {
	w := newWorld(t)
	id, _ := w.insert(w.offering, at(9, 0), "a@example.com")
	w.exec(`UPDATE bookings SET cancelled_at = now() WHERE id = $1`, id)

	if starts := mondayStarts(t, w, openings{offering: w.offering, zone: warsaw(t)}); !starts[0].Equal(at(9, 0)) {
		t.Fatalf("starts = %v; want 09:00 back once cancelled", starts)
	}
}

func TestStartsOfferTheSlotOfTheBookingTheySkip(t *testing.T) {
	w := newWorld(t)
	id, _ := w.insert(w.offering, at(9, 0), "a@example.com")

	if starts := mondayStarts(t, w, openings{offering: w.offering, zone: warsaw(t)}); starts[0].Equal(at(9, 0)) {
		t.Fatal("starts offer a booked slot")
	}

	skipping := openings{offering: w.offering, zone: warsaw(t), skip: id}
	if starts := mondayStarts(t, w, skipping); !starts[0].Equal(at(9, 0)) {
		t.Fatalf("starts skipping the booking = %v; want its own slot free (reschedule)", starts)
	}
}

func TestStartsLeaveOutTheFakeGoogleBusyTimesAskedEveryTime(t *testing.T) {
	w := newWorld(t)
	w.cal.busy = []calendar.Interval{{Start: at(9, 0), End: at(10, 0)}}
	o := openings{offering: w.offering, zone: warsaw(t)}

	starts := mondayStarts(t, w, o)
	mondayStarts(t, w, o)

	if !starts[0].Equal(at(10, 0)) || len(w.cal.calls) != 2 {
		t.Fatalf("starts = %v after %v; want from 10:00, Google asked twice (.:V5)", starts, w.cal.calls)
	}
}

func TestStartsReportGoogleFailingAsDown(t *testing.T) {
	w := newWorld(t)
	w.cal.err = errGoogle

	starts, down, err := w.b.starts(t.Context(), openings{offering: w.offering, zone: warsaw(t)}, monday, monday)
	if err != nil || !down || len(starts) != 16 {
		t.Fatalf("starts = %d, down %v, %v; want 16 without Google, down", len(starts), down, err)
	}
}

func TestStartsReportAnyOtherFailure(t *testing.T) {
	w := newWorld(t)
	o := openings{offering: w.offering, zone: warsaw(t)}

	w.cal.err = errBoom

	_, _, err := w.b.starts(t.Context(), o, monday, monday)
	if !errors.Is(err, errBoom) {
		t.Errorf("starts with the calendar failing otherwise = %v; want errBoom", err)
	}

	w.cal.err = nil
	w.b.db = failingDB{}

	_, _, err = w.b.starts(t.Context(), o, monday, monday)
	if !errors.Is(err, errBoom) {
		t.Errorf("starts with the database failing = %v; want errBoom", err)
	}
}

func TestStartsReportRulesOrSlotsFailing(t *testing.T) {
	w := newWorld(t)
	o := openings{offering: w.offering, zone: warsaw(t)}
	w.b.hours = brokenHours(t)

	_, _, err := w.b.starts(t.Context(), o, monday, monday)
	if !errors.Is(err, errBoom) {
		t.Errorf("starts with availability failing = %v; want errBoom", err)
	}

	w.b.hours = w.hours
	o.zone = nil // slots.ErrZone

	_, _, err = w.b.starts(t.Context(), o, monday, monday)
	if err == nil {
		t.Error("starts without a zone = nil error; want slots' refusal")
	}
}

func TestFreeIsTrueForAFreeSlotStartOnly(t *testing.T) {
	w := newWorld(t)
	o := openings{offering: w.offering, zone: warsaw(t)}
	w.insert(w.offering, at(10, 0), "a@example.com")

	for start, want := range map[time.Time]bool{
		at(9, 0): true, at(9, 15): false, at(10, 0): false, at(17, 0): false, at(9, 0).Add(time.Second): false,
	} {
		got, err := w.b.free(t.Context(), o, start)
		if err != nil || got != want {
			t.Errorf("free(%v) = %v, %v; want %v", start, got, err, want)
		}
	}
}

func TestFreeReadsTheDateInTheBookerZone(t *testing.T) {
	w := newWorld(t)
	ny, _ := time.LoadLocation("America/New_York")

	// 09:00 Warsaw Monday is 03:00 Monday in New York; 23:00 Monday in
	// New York is Tuesday 05:00 in Warsaw, outside the hours.
	ok, err := w.b.free(t.Context(), openings{offering: w.offering, zone: ny}, at(9, 0))
	if !ok || err != nil {
		t.Fatalf("free(09:00 Warsaw) in New York = %v, %v; want true", ok, err)
	}
}

func TestFreeIsErrGoogleWhenGoogleFails(t *testing.T) {
	w := newWorld(t)
	w.cal.err = errGoogle

	ok, err := w.b.free(t.Context(), openings{offering: w.offering, zone: warsaw(t)}, at(9, 0))
	if ok || !errors.Is(err, calendar.ErrGoogle) {
		t.Fatalf("free with Google failing = %v, %v; want ErrGoogle: nothing booked without it (.:V5)", ok, err)
	}
}

func TestFreeReportsAnyOtherFailure(t *testing.T) {
	w := newWorld(t)
	w.cal.err = errBoom

	ok, err := w.b.free(t.Context(), openings{offering: w.offering, zone: warsaw(t)}, at(9, 0))
	if ok || !errors.Is(err, errBoom) || errors.Is(err, calendar.ErrGoogle) {
		t.Fatalf("free with the calendar failing otherwise = %v, %v; want errBoom", ok, err)
	}
}

func TestBookedFindsActiveBookingsADayAroundTheSpan(t *testing.T) {
	w := newWorld(t)
	w.insert(w.offering, at(9, 0).AddDate(0, 0, -4), "far@example.com")
	w.insert(w.offering, at(9, 0).AddDate(0, 0, -2), "near@example.com")

	busy, err := w.b.booked(t.Context(), 0, monday.Add(-24*time.Hour), monday.Add(48*time.Hour))
	if err != nil || len(busy) != 1 || !busy[0].Start.Equal(at(9, 0).AddDate(0, 0, -2)) {
		t.Fatalf("booked = %+v, %v; want only the booking a day before the span", busy, err)
	}
}
