package booking

import (
	"calendex/internal/availability"
	"calendex/internal/booking/queries"
	"calendex/internal/calendar"
	"calendex/internal/slots"
	"context"
	"errors"
	"fmt"
	"slices"
	"time"
)

// day is one calendar day.
const day = 24 * time.Hour

// margin widens the busy span around the local dates, so any zone and
// buffer fits (rails Booking::Openings::MARGIN).
const margin = 2 * day

// openings are the free slot starts of one event type for one booker
// zone (.:V3): the owner's hours from availability, busy from the fake
// Google (asked every time, .:V5) and from active bookings padded by
// their own buffers, the range of the exclusion constraint (.:V2). A
// reschedule leaves its own booking out (skip; 0 is none).
type openings struct {
	offering availability.Offering
	zone     *time.Location
	skip     int64
}

// starts are the free starts on the local dates first..last in the zone
// (each midnight UTC, read by Date()), UTC ascending. With Google failing
// (calendar.ErrGoogle) they are the starts without its busy times, and
// down is true (.:V5, slot page); any other error is returned.
func (b *Booking) starts(ctx context.Context, o openings, first, last time.Time) ([]time.Time, bool, error) {
	from, to := first.Add(-margin), last.Add(margin)

	booked, err := b.booked(ctx, o.skip, from, to)
	if err != nil {
		return nil, false, err
	}

	busy, err := b.busy(ctx, from, to)
	down := errors.Is(err, calendar.ErrGoogle)

	if err != nil && !down {
		return nil, false, err
	}

	starts, err := b.compute(ctx, o, first, last, append(booked, busy...))

	return starts, down, err
}

// free reports whether that UTC start is free now (booking:V2): the
// starts of its local date in the zone, Google asked. A Google failure is
// calendar.ErrGoogle: nothing may be booked without it (.:V5).
func (b *Booking) free(ctx context.Context, o openings, start time.Time) (bool, error) {
	year, month, date := start.In(o.zone).Date()
	local := time.Date(year, month, date, 0, 0, 0, 0, time.UTC)

	starts, down, err := b.starts(ctx, o, local, local)
	if err != nil {
		return false, err
	}

	if down {
		return false, fmt.Errorf("booking: busy: %w", calendar.ErrGoogle)
	}

	return slices.ContainsFunc(starts, start.Equal), nil
}

// booked are the padded ranges of active bookings that may touch
// [from, to), a day either side (rails Booking.near).
func (b *Booking) booked(ctx context.Context, skip int64, from, to time.Time) ([]slots.Interval, error) {
	rows, err := queries.New(b.db).PaddedBookings(ctx, queries.PaddedBookingsParams{
		Since: from.Add(-day), Until: to.Add(day), SkipID: skip,
	})
	if err != nil {
		return nil, fmt.Errorf("booking: booked: %w", err)
	}

	busy := make([]slots.Interval, 0, len(rows))
	for _, row := range rows {
		busy = append(busy, slots.Interval{Start: row.PaddedStart, End: row.PaddedEnd})
	}

	return busy, nil
}

// busy are the fake Google's busy intervals in [from, to); none without a
// connected calendar.
func (b *Booking) busy(ctx context.Context, from, to time.Time) ([]slots.Interval, error) {
	intervals, err := b.calendar.Busy(ctx, from, to)
	if err != nil {
		return nil, fmt.Errorf("booking: busy: %w", err)
	}

	busy := make([]slots.Interval, 0, len(intervals))
	for _, i := range intervals {
		busy = append(busy, slots.Interval{Start: i.Start, End: i.End})
	}

	return busy, nil
}

// compute is slots.Compute over the owner's hours and those busy times.
func (b *Booking) compute(
	ctx context.Context, o openings, first, last time.Time, busy []slots.Interval,
) ([]time.Time, error) {
	schedule, err := b.hours.Rules(ctx, o.offering)
	if err != nil {
		return nil, fmt.Errorf("booking: rules: %w", err)
	}

	starts, err := slots.Compute(slots.Query{
		Offering: o.offering, Schedule: schedule, Busy: busy, Now: b.now(),
		Range: slots.Range{First: first, Last: last}, TZ: o.zone,
	})
	if err != nil {
		return nil, fmt.Errorf("booking: slots: %w", err)
	}

	return starts, nil
}
