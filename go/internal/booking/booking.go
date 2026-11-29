package booking

import (
	"calendex/internal/availability"
	"calendex/internal/booking/queries"
	"calendex/internal/calendar"
	"calendex/internal/mail"
	"calendex/internal/slots"
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/riverqueue/river"
	"github.com/riverqueue/river/rivertype"
)

// The event names of booking changes (rails booking README
// Booking::EVENTS), each announced inside the change's transaction.
const (
	Booked      = "booked.booking"
	Rescheduled = "rescheduled.booking"
	Cancelled   = "cancelled.booking"
)

// Event is one change: its name (Booked, Rescheduled, Cancelled), the
// booking's id, and its start (UTC) and SEQUENCE once changed.
type Event struct {
	Name     string
	ID       int64
	StartAt  time.Time
	Sequence int
}

// Listener follows booking changes inside the transaction that makes
// them, so reminder can queue on tx without booking knowing reminder
// (go/internal C1): what it queues commits with the change or not at all
// (.:V8). An error rolls the change back and fails its request.
type Listener func(ctx context.Context, tx pgx.Tx, event Event) error

// DB is the database booking needs: queries, and transactions for a
// booking change and its job together. *pgxpool.Pool and pgx.Tx are one.
type DB interface {
	queries.DBTX
	Begin(ctx context.Context) (pgx.Tx, error)
}

// Calendar is what booking needs of the calendar node: busy times and
// the owner's event for each booking. *calendar.Calendar is one.
type Calendar interface {
	Busy(ctx context.Context, from, to time.Time) ([]calendar.Interval, error)
	InsertEvent(ctx context.Context, invite calendar.Invite) (*calendar.Event, error)
	UpdateEvent(ctx context.Context, id string, invite calendar.Invite) (*calendar.Event, error)
	DeleteEvent(ctx context.Context, id string) error
}

// Mailer sends a booking's mail to booker and owner; *mail.Mailer is one.
type Mailer interface {
	DeliverBooking(ctx context.Context, kind mail.Kind, booking mail.Booking) error
}

// Jobs inserts River jobs inside a transaction; *river.Client[pgx.Tx]
// is one.
type Jobs interface {
	InsertTx(ctx context.Context, tx pgx.Tx, args river.JobArgs, opts *river.InsertOpts) (
		*rivertype.JobInsertResult, error)
}

// Deps are the nodes booking builds on (go/internal C1).
type Deps struct {
	Hours    *availability.Availability
	Calendar Calendar
	Mailer   Mailer
}

// Booking is the booking node: the booker pages, the admin list, the
// notice job and the bookings other nodes read, over one database.
type Booking struct {
	db        DB
	hours     *availability.Availability
	calendar  Calendar
	mailer    Mailer
	baseURL   string
	sealer    sealer
	now       func() time.Time
	listeners []Listener
}

// New is the booking node for cfg over db, built on deps; cfg is read
// once at boot (ConfigFromEnv).
func New(cfg Config, db DB, deps Deps) *Booking {
	return &Booking{
		db:       db,
		hours:    deps.Hours,
		calendar: deps.Calendar,
		mailer:   deps.Mailer,
		baseURL:  cfg.BaseURL,
		sealer:   newSealer(cfg.sealKey()),
		now:      time.Now,
	}
}

// Follow adds a listener for every change; call it at boot, before
// serving.
func (b *Booking) Follow(listener Listener) {
	b.listeners = append(b.listeners, listener)
}

// Summary is a booking as the other nodes see it (rails booking README
// Booking::Summary): times UTC (.:V4), TZ the booker's zone, CreatedAt
// when it was booked, CancelledAt nil while active, Sequence the .ics
// SEQUENCE (.:V7).
type Summary struct {
	ID          int64
	EventTypeID int64
	StartAt     time.Time
	EndAt       time.Time
	Name        string
	Email       string
	TZ          string
	CreatedAt   time.Time
	CancelledAt *time.Time
	Sequence    int
}

// Active reports whether it is still on.
func (s Summary) Active() bool { return s.CancelledAt == nil }

// Find is the booking with that id; false when there is none.
func (b *Booking) Find(ctx context.Context, id int64) (Summary, bool, error) {
	row, err := queries.New(b.db).SummaryByID(ctx, id)
	if errors.Is(err, pgx.ErrNoRows) {
		return Summary{}, false, nil
	}

	if err != nil {
		return Summary{}, false, fmt.Errorf("booking: find: %w", err)
	}

	return summaryOf(queries.UpcomingBookingsRow(row)), true, nil
}

// Upcoming are the active bookings starting in [since, until), by start.
func (b *Booking) Upcoming(ctx context.Context, since, until time.Time) ([]Summary, error) {
	rows, err := queries.New(b.db).UpcomingBookings(ctx, queries.UpcomingBookingsParams{
		Since: since.UTC(), Until: until.UTC(),
	})
	if err != nil {
		return nil, fmt.Errorf("booking: upcoming: %w", err)
	}

	summaries := make([]Summary, 0, len(rows))
	for _, row := range rows {
		summaries = append(summaries, summaryOf(row))
	}

	return summaries, nil
}

// Mail is the booking with that id as mail sends it, without the
// /b/:token link, which only the booker holds (.:V9); false when there
// is none.
func (b *Booking) Mail(ctx context.Context, id int64) (mail.Booking, bool, error) {
	rec, found, err := b.byID(ctx, id)
	if !found {
		return mail.Booking{}, false, err
	}

	title, err := b.title(ctx, rec.EventTypeID)
	if err != nil {
		return mail.Booking{}, false, err
	}

	return mailOf(rec, title, ""), true, nil
}

// announce tells every listener of a change, inside its transaction.
func (b *Booking) announce(ctx context.Context, tx pgx.Tx, event Event) error {
	errs := make([]error, 0, len(b.listeners))

	for _, listener := range b.listeners {
		errs = append(errs, listener(ctx, tx, event))
	}

	return errors.Join(errs...)
}

// record is a bookings row as the pages and the job read it.
type record struct {
	ID            int64
	EventTypeID   int64
	StartAt       time.Time
	EndAt         time.Time
	Name          string
	Email         string
	Answers       []byte
	TZ            string
	GoogleEventID string
	MeetURL       string
	CancelledAt   *time.Time
	Sequence      int32
	CreatedAt     time.Time
	// Padded is the range the exclusion constraint guards: buffers
	// included (.:V2).
	Padded slots.Interval
}

// cancelled reports whether the booker cancelled it.
func (r record) cancelled() bool { return r.CancelledAt != nil }

// started reports whether its start has passed: the token is gone (.:V9,
// booking:V4).
func (r record) started(now time.Time) bool { return !r.StartAt.After(now) }

// byID is the booking with that id; false when there is none.
func (b *Booking) byID(ctx context.Context, id int64) (record, bool, error) {
	row, err := queries.New(b.db).BookingByID(ctx, id)

	return found(row, err)
}

// byToken is the booking of a raw token; false when there is none.
func (b *Booking) byToken(ctx context.Context, token string) (record, bool, error) {
	row, err := queries.New(b.db).BookingByToken(ctx, digest(token))

	return found(queries.BookingByIDRow(row), err)
}

// found is the row as a record, false for no row, or the error.
func found(row queries.BookingByIDRow, err error) (record, bool, error) {
	if errors.Is(err, pgx.ErrNoRows) {
		return record{}, false, nil
	}

	if err != nil {
		return record{}, false, fmt.Errorf("booking: read: %w", err)
	}

	return record{
		ID: row.ID, EventTypeID: row.EventTypeID, StartAt: row.StartAt, EndAt: row.EndAt,
		Name: row.Name, Email: row.Email, Answers: row.Answers, TZ: row.Tz,
		GoogleEventID: row.GoogleEventID, MeetURL: row.MeetUrl, CancelledAt: row.CancelledAt,
		Sequence: row.Sequence, CreatedAt: row.CreatedAt,
		Padded: slots.Interval{Start: row.PaddedStart, End: row.PaddedEnd},
	}, true, nil
}

// summaryOf is a summary row as a Summary.
func summaryOf(row queries.UpcomingBookingsRow) Summary {
	return Summary{
		ID: row.ID, EventTypeID: row.EventTypeID, StartAt: row.StartAt, EndAt: row.EndAt,
		Name: row.Name, Email: row.Email, TZ: row.Tz, CreatedAt: row.CreatedAt, CancelledAt: row.CancelledAt,
		Sequence: int(row.Sequence),
	}
}
