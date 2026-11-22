package booking

import (
	"calendex/internal/web"
	"errors"
	"net/http"

	"github.com/a-h/templ"
	"github.com/jackc/pgx/v5/pgconn"
)

// slugPattern is the one path segment /:slug takes (rails booking
// README, booking:V5); either router routes static paths (/up, /login,
// /admin) before it, and two-segment ones never reach it.
const slugPattern = "{slug:[a-z0-9-]+}"

// exclusionViolation is PostgreSQL's SQLSTATE for an EXCLUDE constraint
// refusing a row: bookings_no_overlap (.:V2, booking:V1).
const exclusionViolation = "23P01"

// deadlockDetected is PostgreSQL's SQLSTATE for a transaction it aborted
// to end a deadlock; overlapping exclusion checks can meet one (go
// booking README).
const deadlockDetected = "40P01"

// deadlockTries is how many times a booking change runs before a
// deadlock counts as the slot taken.
const deadlockTries = 3

// The refusal reasons (rails booking locale), one #problem page each.
const (
	notFoundMessage = "There is nothing here. The link may be mistyped, or the event type is no longer offered."
	goneMessage     = "This booking has started, so its link no longer works."
	takenMessage    = "That time is no longer free. Pick another one."
	googleMessage   = "The calendar cannot be reached right now, so nothing was booked. Try again in a moment."
	startAtMessage  = "That start time is not a valid time."
)

// site is the node's pages with the River client their changes enqueue
// the notice job on.
type site struct {
	*Booking

	jobs Jobs
}

// Routes is root §I GET /, GET /:slug, POST /:slug/bookings, GET
// /b/:token, POST /b/:token/cancel, GET | POST /b/:token/reschedule and
// GET /admin, each change enqueueing its notice job through jobs. auth's
// Gate guards /admin and checks CSRF on every POST (.:V11).
func (b *Booking) Routes(jobs Jobs) web.Table {
	s := &site{Booking: b, jobs: jobs}

	return web.Table{Routes: []web.Route{
		{Method: http.MethodGet, Path: "/", Handle: s.index},
		{Method: http.MethodGet, Path: "/admin", Handle: s.admin},
		{Method: http.MethodGet, Path: "/b/{token}", Handle: s.confirmation},
		{Method: http.MethodPost, Path: "/b/{token}/cancel", Handle: s.cancel},
		{Method: http.MethodGet, Path: "/b/{token}/reschedule", Handle: s.rescheduleForm},
		{Method: http.MethodPost, Path: "/b/{token}/reschedule", Handle: s.reschedule},
		{Method: http.MethodGet, Path: "/" + slugPattern, Handle: s.show},
		{Method: http.MethodPost, Path: "/" + slugPattern + "/bookings", Handle: s.create},
	}}
}

// failedText is the 500's text for an error the booker cannot fix.
const failedText = "something went wrong"

// render is page with status, rendered in full first so a failed render
// is a 500, not half a page.
func render(status int, page templ.Component) web.Reply { return web.Page(status, page, failedText) }

// problem is the one refusal page, #problem, with that status.
func problem(status int, message string) web.Reply { return render(status, problemPage(message)) }

// failed answers 500 for an error the booker cannot fix.
func failed() web.Reply { return web.Error(http.StatusInternalServerError, failedText) }

// taken reports whether err is the exclusion constraint refusing a row,
// or a deadlock still there after the retries: another booking took the
// range first (booking:V1).
func taken(err error) bool {
	var pgErr *pgconn.PgError

	return errors.As(err, &pgErr) && (pgErr.Code == exclusionViolation || pgErr.Code == deadlockDetected)
}

// deadlocked reports whether PostgreSQL aborted the transaction to end a
// deadlock.
func deadlocked(err error) bool {
	var pgErr *pgconn.PgError

	return errors.As(err, &pgErr) && pgErr.Code == deadlockDetected
}
