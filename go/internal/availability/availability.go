package availability

import (
	"calendex/internal/availability/queries"
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/jackc/pgx/v5"
)

// Kind says what a date override does (rails availability README).
type Kind string

// The two kinds: Add opens hours on a date, Remove closes them and wins
// over both the weekly ranges and an Add (.:V3).
const (
	Add    Kind = "add"
	Remove Kind = "remove"
)

// Offering is an event type as the booker side sees it (availability
// §I): what slots computes with (.:V3) and booking shows, a value, never
// a row. Minutes and days as stored.
type Offering struct {
	ID              int64
	Slug            string
	Name            string
	DurationMin     int
	BufferBeforeMin int
	BufferAfterMin  int
	MinNoticeMin    int
	HorizonDays     int
	Questions       []Question
}

// Weekly is one weekly range: on Weekday (0 Sunday .. 6 Saturday, as
// time.Weekday) from StartTime to EndTime, "HH:MM" wall-clock in the
// owner's zone, end exclusive (.:V4).
type Weekly struct {
	Weekday   time.Weekday
	StartTime string
	EndTime   string
}

// Override is one date override: on Date, a local calendar date in the
// owner's zone held as midnight UTC (read its Year, Month and Day), Kind
// opens or closes StartTime to EndTime, "HH:MM" wall-clock, end exclusive.
type Override struct {
	Date      time.Time
	StartTime string
	EndTime   string
	Kind      Kind
}

// Schedule is what slots needs to place an event type's slots
// (availability §I rules(event_type), .:V3, .:V4): the zone every time
// is wall-clock in, the weekly ranges and the date overrides. Turning
// them into UTC instants, DST included, is slots' job.
type Schedule struct {
	TimeZone  *time.Location
	Weekly    []Weekly
	Overrides []Override
}

// Availability is the availability node: its admin pages and the values
// slots and booking read, over one database, in one zone.
type Availability struct {
	db   queries.DBTX
	zone *time.Location
	now  func() time.Time
}

// New is the availability node for cfg over db; an unknown zone is an
// error, so cmd/calendex stops the boot (rails availability README).
func New(cfg Config, db queries.DBTX) (*Availability, error) {
	zone, err := cfg.location()
	if err != nil {
		return nil, err
	}

	return &Availability{db: db, zone: zone, now: time.Now}, nil
}

// TimeZone is the owner's zone, CALENDEX_TIME_ZONE (.:V4).
func (a *Availability) TimeZone() *time.Location { return a.zone }

// EventTypes are the active event types by name (root §I `/`).
func (a *Availability) EventTypes(ctx context.Context) ([]Offering, error) {
	rows, err := queries.New(a.db).ListActiveEventTypes(ctx)
	if err != nil {
		return nil, fmt.Errorf("availability: event types: %w", err)
	}

	offerings := make([]Offering, 0, len(rows))
	for _, row := range rows {
		offerings = append(offerings, offering(row))
	}

	return offerings, nil
}

// EventType is the active event type at /:slug; false when there is none.
func (a *Availability) EventType(ctx context.Context, slug string) (Offering, bool, error) {
	return found(queries.New(a.db).ActiveEventTypeBySlug(ctx, slug))
}

// EventTypeByID is any event type, inactive too, for a booking that
// outlives its event type being switched off; false when there is none.
func (a *Availability) EventTypeByID(ctx context.Context, id int64) (Offering, bool, error) {
	return found(queries.New(a.db).EventTypeByID(ctx, id))
}

// Rules is the owner's hours for event (availability §I
// rules(event_type)): every weekly range by weekday then start, and the
// overrides from today to today + HorizonDays, today in the owner's zone.
func (a *Availability) Rules(ctx context.Context, event Offering) (Schedule, error) {
	q := queries.New(a.db)

	rules, err := q.ListRules(ctx)
	if err != nil {
		return Schedule{}, fmt.Errorf("availability: rules: %w", err)
	}

	year, month, day := a.now().In(a.zone).Date()
	today := time.Date(year, month, day, 0, 0, 0, 0, time.UTC)

	overrides, err := q.ListOverridesBetween(ctx, queries.ListOverridesBetweenParams{
		First: today, Last: today.AddDate(0, 0, event.HorizonDays),
	})
	if err != nil {
		return Schedule{}, fmt.Errorf("availability: overrides: %w", err)
	}

	schedule := Schedule{
		TimeZone:  a.zone,
		Weekly:    make([]Weekly, 0, len(rules)),
		Overrides: make([]Override, 0, len(overrides)),
	}
	for _, rule := range rules {
		schedule.Weekly = append(schedule.Weekly, weekly(rule))
	}

	for _, row := range overrides {
		schedule.Overrides = append(schedule.Overrides, override(queries.ListOverridesRow(row)))
	}

	return schedule, nil
}

// found is row as an Offering, false for no row, or the error.
func found(row queries.EventType, err error) (Offering, bool, error) {
	if errors.Is(err, pgx.ErrNoRows) {
		return Offering{}, false, nil
	}

	if err != nil {
		return Offering{}, false, fmt.Errorf("availability: event type: %w", err)
	}

	return offering(row), true, nil
}

func offering(row queries.EventType) Offering {
	return Offering{
		ID:              row.ID,
		Slug:            row.Slug,
		Name:            row.Name,
		DurationMin:     int(row.DurationMin),
		BufferBeforeMin: int(row.BufferBeforeMin),
		BufferAfterMin:  int(row.BufferAfterMin),
		MinNoticeMin:    int(row.MinNoticeMin),
		HorizonDays:     int(row.HorizonDays),
		Questions:       decodeQuestions(row.Questions),
	}
}

func weekly(row queries.ListRulesRow) Weekly {
	return Weekly{Weekday: time.Weekday(row.Weekday), StartTime: row.StartTime, EndTime: row.EndTime}
}

func override(row queries.ListOverridesRow) Override {
	return Override{Date: row.Date, StartTime: row.StartTime, EndTime: row.EndTime, Kind: Kind(row.Kind)}
}
