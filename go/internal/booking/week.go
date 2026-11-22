package booking

import (
	"calendex/internal/availability"
	"context"
	"net/url"
	"time"
)

// weekDays is how many local dates one slot page shows (root §I).
const weekDays = 7

// dateLayout is the `week` param and the day section ids, YYYY-MM-DD.
const dateLayout = "2006-01-02"

// week is one slot page (root §I `/:slug?week&tz`): 7 local dates from
// first in the zone and the free starts on them. When the fake Google
// fails the starts leave its busy out and googleDown is set, for the page
// notice (.:V5).
type week struct {
	offering   availability.Offering
	zone       *time.Location
	first      time.Time
	starts     []time.Time
	googleDown bool
}

// slotDay is one date of the page and its starts, local to the zone.
type slotDay struct {
	date   time.Time
	starts []time.Time
}

// weekOf is the slot week of the openings from that first date (midnight
// UTC, read by Date()), Google asked.
func (b *Booking) weekOf(ctx context.Context, o openings, first time.Time) (week, error) {
	starts, down, err := b.starts(ctx, o, first, first.AddDate(0, 0, weekDays-1))
	if err != nil {
		return week{}, err
	}

	return week{offering: o.offering, zone: o.zone, first: first, starts: starts, googleDown: down}, nil
}

// firstOf is the first date of a week param (YYYY-MM-DD), else today in
// the zone, as midnight UTC.
func firstOf(param string, zone *time.Location, now time.Time) time.Time {
	first, err := time.Parse(dateLayout, param)
	if err != nil {
		year, month, date := now.In(zone).Date()

		return time.Date(year, month, date, 0, 0, 0, 0, time.UTC)
	}

	return first
}

// days are the 7 dates, each with its starts in the zone, in order.
func (w week) days() []slotDay {
	days := make([]slotDay, weekDays)
	for i := range days {
		days[i].date = w.first.AddDate(0, 0, i)
	}

	for _, start := range w.starts {
		local := start.In(w.zone)
		year, month, date := local.Date()
		index := int(time.Date(year, month, date, 0, 0, 0, 0, time.UTC).Sub(w.first) / day)

		if index >= 0 && index < weekDays {
			days[index].starts = append(days[index].starts, local)
		}
	}

	return days
}

// previous is the query string of the week before, same zone.
func (w week) previous() string { return w.query(-weekDays) }

// following is the query string of the week after, same zone.
func (w week) following() string { return w.query(weekDays) }

// query is `?tz=..&week=..` for the week that many days away, keys
// sorted as Rails' to_query.
func (w week) query(days int) string {
	return "?" + url.Values{
		"tz":   {w.zone.String()},
		"week": {w.first.AddDate(0, 0, days).Format(dateLayout)},
	}.Encode()
}
