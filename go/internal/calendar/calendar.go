package calendar

import (
	"calendex/internal/calendar/queries"
	"context"
	"errors"
	"fmt"
	"math"
	"net/http"
	"time"
)

// Timeout is the most any one HTTP request to Google may take, connect,
// write and read together (calendar:V3, .:V5). A refresh and its retry are
// separate requests, each with its own Timeout.
const Timeout = 2 * time.Second

// newClient is the one client for every call to Google, API and OAuth
// (calendar:V4). Its transport keeps every connection a call leaves idle,
// so the idle pool grows to the peak of concurrent calls and each later
// call reuses one; idle connections close after the default 90 s.
// http.DefaultTransport keeps 2 per host and closes the rest, so under load
// nearly every call dialled and its closed socket sat in TIME_WAIT until
// the machine ran out of ephemeral ports (calendar B1). No C8 quantity
// bounds that peak: the server caps no in-flight requests and a call holds
// no DB connection, so a pool sized to GOMAXPROCS still churns.
func newClient() *http.Client {
	transport, _ := http.DefaultTransport.(*http.Transport)
	transport = transport.Clone()
	transport.MaxIdleConns = 0 // no total cap
	transport.MaxIdleConnsPerHost = math.MaxInt

	return &http.Client{Timeout: Timeout, Transport: transport}
}

// ErrGoogle is every Google failure (calendar §I "| error"): unreachable,
// over Timeout, a body that is not JSON, any non-2xx answer, a refused
// refresh, or a 401 after the one refresh (calendar:V2). Callers decide:
// the slot page shows slots without external busy, a booking POST answers
// 503, the insert job retries. Test with errors.Is.
var ErrGoogle = errors.New("calendar: Google failed")

// Interval is a busy time, UTC, End exclusive (.:V3, .:V5).
type Interval struct {
	Start, End time.Time
}

// Invite is a booking as the calendar sees it (calendar §I insert |
// update): booking builds it from its own record. ID is the booking id,
// sent as the Meet createRequest id, so a retried insert asks for the same
// conference (.:V6). Times are UTC (.:V4); Email is the booker, the one
// invited attendee. The caller owns Summary: the fake Google fails any
// insert whose summary holds "[fail]".
type Invite struct {
	ID             int64
	Summary        string
	StartAt, EndAt time.Time
	Email          string
}

// Event is a calendar event Google holds (calendar §I): its ID, for
// update and delete, and its Meet link (.:V6), "" when Google made none.
type Event struct {
	ID      string
	MeetURL string
}

// Calendar is the calendar node: the owner's Google calendar as the other
// nodes see it, and the /admin/calendar pages. Every call goes to Google,
// uncached (.:V5, root C4). Without a connected calendar there is nothing
// to ask: Busy is empty and the event calls do nothing.
type Calendar struct {
	db     queries.DBTX
	cfg    Config
	sealer sealer
	http   *http.Client
	now    func() time.Time
}

// New is the calendar node for cfg, its credential in db; cfg is read
// once at boot (ConfigFromEnv).
func New(cfg Config, db queries.DBTX) *Calendar {
	return &Calendar{
		db:     db,
		cfg:    cfg,
		sealer: newSealer(cfg.SecretKey),
		http:   newClient(),
		now:    time.Now,
	}
}

// Connected reports whether the owner connected a Google calendar.
func (c *Calendar) Connected(ctx context.Context) (bool, error) {
	connected, err := queries.New(c.db).CredentialExists(ctx)
	if err != nil {
		return false, fmt.Errorf("calendar: read the credential: %w", err)
	}

	return connected, nil
}

// Busy is the busy intervals between from and to (.:V3, .:V5); none
// without a connected calendar.
func (c *Calendar) Busy(ctx context.Context, from, to time.Time) ([]Interval, error) {
	client, err := c.api(ctx)
	if client == nil {
		return nil, err
	}

	return client.busy(ctx, from, to)
}

// InsertEvent inserts the invite's event with a Meet link (.:V6); nil
// without a connected calendar.
func (c *Calendar) InsertEvent(ctx context.Context, invite Invite) (*Event, error) {
	client, err := c.api(ctx)
	if client == nil {
		return nil, err
	}

	return client.insertEvent(ctx, invite)
}

// UpdateEvent moves the event with that id to match the invite (.:V7);
// nil without a connected calendar.
func (c *Calendar) UpdateEvent(ctx context.Context, id string, invite Invite) (*Event, error) {
	client, err := c.api(ctx)
	if client == nil {
		return nil, err
	}

	return client.updateEvent(ctx, id, invite)
}

// DeleteEvent deletes the event with that id (.:V7); nothing without a
// connected calendar.
func (c *Calendar) DeleteEvent(ctx context.Context, id string) error {
	client, err := c.api(ctx)
	if client == nil {
		return err
	}

	return client.deleteEvent(ctx, id)
}

// api is the client for the connected credential; nil and no error when
// there is none, nil and the error when it cannot be read.
func (c *Calendar) api(ctx context.Context) (*api, error) {
	cred, err := c.current(ctx)
	if cred == nil {
		return nil, err
	}

	return &api{calendar: c, cred: cred}, nil
}
