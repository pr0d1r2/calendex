package booking

import (
	"calendex/internal/availability"
	"calendex/internal/calendar"
	"calendex/internal/mail"
	"context"
	"fmt"
	"strconv"
	"time"
)

// untitled is the title of a booking whose event type is gone (rails
// booking README).
const untitled = "Meeting"

// title is the event type's name, kept when it was switched off, else
// untitled.
func (b *Booking) title(ctx context.Context, eventTypeID int64) (string, error) {
	offering, ok, err := b.hours.EventTypeByID(ctx, eventTypeID)
	if err != nil {
		return "", fmt.Errorf("booking: title: %w", err)
	}

	if !ok {
		return untitled, nil
	}

	return offering.Name, nil
}

// invite is the event the owner's calendar holds for a booking (.:V6,
// .:V7).
func invite(rec record, title string) calendar.Invite {
	return calendar.Invite{ID: rec.ID, Summary: title, StartAt: rec.StartAt, EndAt: rec.EndAt, Email: rec.Email}
}

// mailOf is the mail value of a booking; url is the booker's /b/:token
// link, "" when the raw token is not at hand (.:V9).
func mailOf(rec record, title, url string) mail.Booking {
	return mail.Booking{
		ID: rec.ID, Title: title, StartAt: rec.StartAt, EndAt: rec.EndAt, Name: rec.Name, Email: rec.Email,
		TimeZone: rec.TZ, URL: url, MeetURL: rec.MeetURL, Sequence: int(rec.Sequence),
	}
}

// link is the absolute /b/:token link on the local server.
func (b *Booking) link(token string) string { return b.baseURL + "/b/" + token }

// The time formats of the pages (rails booking locale): a day heading,
// a slot's clock and a booking's start.
const (
	dayFormat    = "Monday 2 January 2006"
	clockFormat  = "15:04"
	momentFormat = "Monday 2 January 2006, 15:04"
)

// minutes is an event type's length, "30 min".
func minutes(offering availability.Offering) string {
	return strconv.Itoa(offering.DurationMin) + " min"
}

// when is a booking's time in a zone, "Monday 7 December 2026, 09:00-09:30".
func when(start, end time.Time, zone *time.Location) string {
	return start.In(zone).Format(momentFormat) + "-" + end.In(zone).Format(clockFormat)
}
