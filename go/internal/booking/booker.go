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
	"net/http"
	"slices"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/jackc/pgx/v5"
)

// index is GET /: the active event types, by name.
func (s *site) index(w http.ResponseWriter, r *http.Request) {
	offerings, err := s.hours.EventTypes(r.Context())
	if err != nil {
		failed(w)

		return
	}

	//nolint:contextcheck // a templ component takes its context at Render, inside render.
	render(w, r, http.StatusOK, indexPage(offerings))
}

// show is GET /:slug?week&tz: the slot page (.:V3, .:V4, .:V5); an
// unknown or inactive slug is 404.
func (s *site) show(w http.ResponseWriter, r *http.Request) {
	offering, ok := s.offering(w, r)
	if !ok {
		return
	}

	s.slotPage(w, r, http.StatusOK, offering, r.FormValue("tz"), slotForm{})
}

// create is POST /:slug/bookings (root §I): 303 /b/:token, 409 when the
// slot is not free now (booking:V2) or another POST took it first (the
// exclusion constraint, booking:V1, .:V2), 422 for invalid fields, 503
// when the fake Google cannot say what is busy (.:V5). The booking and
// its notice job commit together; the job inserts the event and
// confirms after (.:V6).
func (s *site) create(w http.ResponseWriter, r *http.Request) {
	offering, ok := s.offering(w, r)
	if !ok {
		return
	}

	req := readRequest(r)
	if errs := req.refusals(offering.Questions); len(errs) > 0 {
		form := slotForm{name: req.Name, email: req.Email, answers: req.Answers, errs: errs}
		s.slotPage(w, r, http.StatusUnprocessableEntity, offering, req.TZ, form)

		return
	}

	start, _ := startTime(req.StartAt)
	zone, _ := zoneNamed(req.TZ)

	isFree, err := s.free(r.Context(), openings{offering: offering, zone: zone}, start)
	//nolint:contextcheck // problem renders with the request's context.
	if !s.placeable(w, r, isFree, err) {
		return
	}

	token, id, err := s.book(r.Context(), offering, req, start, zone)
	s.changed(w, r, err, Booked, id, token)
}

// slotPage renders the slot page of the offering in the zone tz names,
// else the owner's, for the week param, else this week.
func (s *site) slotPage(
	w http.ResponseWriter, r *http.Request, status int, offering availability.Offering, tz string, form slotForm,
) {
	zone := s.zoneOr(tz)

	first := firstOf(r.FormValue("week"), zone, s.now())

	week, err := s.weekOf(r.Context(), openings{offering: offering, zone: zone}, first)
	if err != nil {
		failed(w)

		return
	}

	//nolint:contextcheck // a templ component takes its context at Render, inside render.
	render(w, r, status, slotPage(week, form))
}

// offering is the active event type of the {slug}; false once it has
// answered 404 or 500.
func (s *site) offering(w http.ResponseWriter, r *http.Request) (availability.Offering, bool) {
	offering, ok, err := s.hours.EventType(r.Context(), chi.URLParam(r, "slug"))
	if err != nil {
		failed(w)

		return offering, false
	}

	if !ok {
		//nolint:contextcheck // problem renders with the request's context.
		problem(w, r, http.StatusNotFound, notFoundMessage)
	}

	return offering, ok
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
// answered; else it has answered 503 for Google (.:V5), 500, or 409 for a
// slot not free now (booking:V2).
func (*site) placeable(w http.ResponseWriter, r *http.Request, isFree bool, err error) bool {
	switch {
	case errors.Is(err, calendar.ErrGoogle):
		problem(w, r, http.StatusServiceUnavailable, googleMessage)
	case err != nil:
		failed(w)
	case !isFree:
		problem(w, r, http.StatusConflict, takenMessage)
	default:
		return true
	}

	return false
}

// changed answers a committed change: listeners told, then 303
// /b/:token; 409 when the exclusion constraint refused it (booking:V1),
// 500 for any other error.
func (s *site) changed(w http.ResponseWriter, r *http.Request, err error, event string, id int64, token string) {
	if err == nil {
		err = s.announce(r.Context(), event, id)
	}

	switch {
	case taken(err):
		//nolint:contextcheck // problem renders with the request's context.
		problem(w, r, http.StatusConflict, takenMessage)
	case err != nil:
		failed(w)
	default:
		back(w, r, token)
	}
}

// book stores the booking and its confirmation job in one transaction:
// its id and the raw token, which lives only in the 303 Location and,
// sealed, the job (.:V9).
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

		return s.enqueue(ctx, tx, id, mail.Confirmation, token)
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
