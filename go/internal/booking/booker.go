package booking

import (
	"calendex/internal/availability"
	"calendex/internal/booking/queries"
	"calendex/internal/calendar"
	"calendex/internal/mail"
	"calendex/internal/slots"
	"calendex/internal/web"
	"context"
	"errors"
	"fmt"
	"net/http"
	"slices"
	"time"

	"github.com/jackc/pgx/v5"
)

// index is GET /: the active event types, by name.
func (s *site) index(req web.Request) web.Reply {
	offerings, err := s.hours.EventTypes(req.Context())
	if err != nil {
		return failed()
	}

	return render(http.StatusOK, indexPage(offerings))
}

// show is GET /:slug?week&tz: the slot page (.:V3, .:V4, .:V5); an
// unknown or inactive slug is 404.
func (s *site) show(req web.Request) web.Reply {
	offering, refusal, ok := s.offering(req)
	if !ok {
		return refusal
	}

	return s.slotPage(req, http.StatusOK, offering, req.FormValue("tz"), slotForm{})
}

// create is POST /:slug/bookings (root §I): 303 /b/:token, 409 when the
// slot is not free now (booking:V2) or another POST took it first (the
// exclusion constraint, booking:V1, .:V2), 422 for invalid fields, 503
// when the fake Google cannot say what is busy (.:V5). The booking and
// its notice job commit together; the job inserts the event and
// confirms after (.:V6).
func (s *site) create(req web.Request) web.Reply {
	offering, refusal, ok := s.offering(req)
	if !ok {
		return refusal
	}

	sent := readRequest(req)
	if errs := sent.refusals(offering.Questions); len(errs) > 0 {
		form := slotForm{name: sent.Name, email: sent.Email, answers: sent.Answers, errs: errs}

		return s.slotPage(req, http.StatusUnprocessableEntity, offering, sent.TZ, form)
	}

	start, _ := startTime(sent.StartAt)
	zone, _ := zoneNamed(sent.TZ)

	isFree, err := s.free(req.Context(), openings{offering: offering, zone: zone}, start)
	if refusal, ok := placeable(isFree, err); !ok {
		return refusal
	}

	token, _, err := s.book(req.Context(), offering, sent, start, zone)

	return s.changed(err, token)
}

// slotPage renders the slot page of the offering in the zone tz names,
// else the owner's, for the week param, else this week.
func (s *site) slotPage(
	req web.Request, status int, offering availability.Offering, tz string, form slotForm,
) web.Reply {
	zone := s.zoneOr(tz)

	first := firstOf(req.FormValue("week"), zone, s.now())

	week, err := s.weekOf(req.Context(), openings{offering: offering, zone: zone}, first)
	if err != nil {
		return failed()
	}

	return render(status, slotPage(week, form))
}

// offering is the active event type of the {slug}; else false and the
// answer: 404 or 500.
func (s *site) offering(req web.Request) (availability.Offering, web.Reply, bool) {
	offering, ok, err := s.hours.EventType(req.Context(), req.Param("slug"))
	if err != nil {
		return offering, failed(), false
	}

	if !ok {
		return offering, problem(http.StatusNotFound, notFoundMessage), false
	}

	return offering, web.Reply{}, true
}

// zoneOr is the zone tz names, else the owner's (root §I).
func (b *Booking) zoneOr(tz string) *time.Location {
	zone, ok := zoneNamed(tz)
	if !ok {
		return b.hours.TimeZone()
	}

	return zone
}

// placeable reports whether a booking or move may go ahead on what free
// answered; else the answer: 503 for Google (.:V5), 500, or 409 for a
// slot not free now (booking:V2).
func placeable(isFree bool, err error) (web.Reply, bool) {
	switch {
	case errors.Is(err, calendar.ErrGoogle):
		return problem(http.StatusServiceUnavailable, googleMessage), false
	case err != nil:
		return failed(), false
	case !isFree:
		return problem(http.StatusConflict, takenMessage), false
	default:
		return web.Reply{}, true
	}
}

// changed answers a change: 303 /b/:token once committed; 409 when the
// exclusion constraint refused it (booking:V1), 500 for any other error.
func (*site) changed(err error, token string) web.Reply {
	switch {
	case taken(err):
		return problem(http.StatusConflict, takenMessage)
	case err != nil:
		return failed()
	default:
		return back(token)
	}
}

// book stores the booking, its confirmation job and what the listeners
// queue (the reminder, .:V8) in one transaction: the raw token, which
// lives only in the 303 Location and, sealed, the job (.:V9), and its id.
func (s *site) book(
	ctx context.Context, offering availability.Offering, req request, start time.Time, zone *time.Location,
) (string, int64, error) {
	token := newToken()

	var id int64

	end := start.Add(time.Duration(offering.DurationMin) * time.Minute)
	padded := slots.Interval{
		Start: start.Add(-time.Duration(offering.BufferBeforeMin) * time.Minute),
		End:   end.Add(time.Duration(offering.BufferAfterMin) * time.Minute),
	}

	err := s.inTx(ctx, func(ctx context.Context, tx pgx.Tx) error {
		err := lockDays(ctx, tx, padded)
		if err != nil {
			return err
		}

		id, err = queries.New(tx).InsertBooking(ctx, queries.InsertBookingParams{
			EventTypeID: offering.ID, StartAt: start,
			EndAt:           end,
			BufferBeforeMin: int32(offering.BufferBeforeMin), //nolint:gosec // availability keeps minutes in int32.
			BufferAfterMin:  int32(offering.BufferAfterMin),  //nolint:gosec // as above.
			Name:            trim(req.Name), Email: trim(req.Email),
			Answers: req.answersJSON(offering.Questions), Tz: zone.String(),
			TokenSha256: digest(token), Now: s.now().UTC(),
		})
		if err != nil {
			return fmt.Errorf("booking: insert: %w", err)
		}

		err = s.enqueue(ctx, tx, id, mail.Confirmation, token)
		if err != nil {
			return err
		}

		return s.announce(ctx, tx, Event{Name: Booked, ID: id, StartAt: start})
	})

	return token, id, err
}

// lockDays takes the transaction's advisory lock of every UTC date the
// padded ranges touch, ascending, as its first statements (root V2, root
// B8, booking B3): overlapping writes queue on a shared date instead of
// waiting on each other in the exclusion check until PostgreSQL breaks
// the cycle after deadlock_timeout. The locks end with the transaction.
func lockDays(ctx context.Context, tx pgx.Tx, ranges ...slots.Interval) error {
	q := queries.New(tx)

	for _, day := range lockDates(ranges...) {
		err := q.LockBookingDay(ctx, day)
		if err != nil {
			return fmt.Errorf("booking: lock %s: %w", day, err)
		}
	}

	return nil
}

// lockDates are the UTC dates ("YYYY-MM-DD") the end-exclusive ranges touch,
// ascending, each once.
func lockDates(ranges ...slots.Interval) []string {
	var dates []string

	for _, r := range ranges {
		last := r.End.UTC().Add(-time.Microsecond)
		from := r.Start.UTC()
		first := time.Date(from.Year(), from.Month(), from.Day(), 0, 0, 0, 0, time.UTC)

		for day := first; !day.After(last); day = day.AddDate(0, 0, 1) {
			dates = append(dates, day.Format(time.DateOnly))
		}
	}

	slices.Sort(dates) // "YYYY-MM-DD" sorts as the dates do.

	return slices.Compact(dates)
}

// enqueue adds the notice job of a change inside its transaction.
func (s *site) enqueue(ctx context.Context, tx pgx.Tx, id int64, kind mail.Kind, token string) error {
	_, err := s.jobs.InsertTx(ctx, tx, NoticeArgs{ID: id, Notice: kind, Sealed: s.sealer.seal(token)}, nil)
	if err != nil {
		return fmt.Errorf("booking: enqueue: %w", err)
	}

	return nil
}

// inTx runs fn in a transaction, committed when fn succeeds. Overlapping
// inserts racing each other can deadlock in the exclusion check (40P01,
// booking B1): it runs again, at most deadlockTries times in all, and a
// last one reads as taken (409, never 500; .:V2).
func (b *Booking) inTx(ctx context.Context, fn func(context.Context, pgx.Tx) error) error {
	var err error

	for range deadlockTries {
		err = b.once(ctx, fn)
		if !deadlocked(err) {
			break
		}
	}

	return err
}

// once runs fn in one transaction, committed when fn succeeds.
func (b *Booking) once(ctx context.Context, fn func(context.Context, pgx.Tx) error) error {
	tx, err := b.db.Begin(ctx)
	if err != nil {
		return fmt.Errorf("booking: begin: %w", err)
	}

	defer func() { _ = tx.Rollback(ctx) }() // after Commit, a no-op.

	err = fn(ctx, tx)
	if err != nil {
		return err
	}

	err = tx.Commit(ctx)
	if err != nil {
		return fmt.Errorf("booking: commit: %w", err)
	}

	return nil
}
