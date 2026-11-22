package booking

import (
	"calendex/internal/availability"
	"calendex/internal/booking/queries"
	"calendex/internal/mail"
	"calendex/internal/slots"
	"context"
	"fmt"
	"net/http"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/jackc/pgx/v5"
)

// booking is the booking of the {token} (its SHA-256, .:V9) and the
// token; false once it has answered 404 for an unknown token, 410 once
// the booking started (booking:V4), or 500.
func (s *site) booking(w http.ResponseWriter, r *http.Request) (record, string, bool) {
	token := chi.URLParam(r, "token")

	rec, ok, err := s.byToken(r.Context(), token)

	switch {
	case err != nil:
		failed(w)
	case !ok:
		//nolint:contextcheck // problem renders with the request's context.
		problem(w, r, http.StatusNotFound, notFoundMessage)
	case rec.started(s.now()):
		//nolint:contextcheck // problem renders with the request's context.
		problem(w, r, http.StatusGone, goneMessage)
	default:
		return rec, token, true
	}

	return rec, token, false
}

// back answers 303 to the booking's page.
func back(w http.ResponseWriter, r *http.Request, token string) {
	// G710: the target is always this site's /b/ path; a {token} holds no slash.
	http.Redirect(w, r, "/b/"+token, http.StatusSeeOther) //nolint:gosec // see above.
}

// confirmation is GET /b/:token (root §I): the booking, with cancel and
// reschedule while it is active, or that it was cancelled.
func (s *site) confirmation(w http.ResponseWriter, r *http.Request) {
	rec, token, ok := s.booking(w, r)
	if !ok {
		return
	}

	title, err := s.title(r.Context(), rec.EventTypeID)
	if err != nil {
		failed(w)

		return
	}

	//nolint:contextcheck // a templ component takes its context at Render, inside render.
	render(w, r, http.StatusOK, confirmationPage(rec, title, token, s.zoneOr(rec.TZ)))
}

// cancel is POST /b/:token/cancel (root §I): cancels, 303 /b/:token. The
// cancel and its notice job commit together; the job deletes the event
// and mails METHOD:CANCEL (.:V7). A second cancel changes nothing and
// mails nothing (rails booking README).
func (s *site) cancel(w http.ResponseWriter, r *http.Request) {
	rec, token, ok := s.booking(w, r)
	if !ok {
		return
	}

	done := false

	err := s.inTx(r.Context(), func(ctx context.Context, tx pgx.Tx) error {
		rows, err := queries.New(tx).CancelBooking(ctx, queries.CancelBookingParams{
			Now: s.now().UTC(), ID: rec.ID,
		})
		if err != nil {
			return fmt.Errorf("booking: cancel: %w", err)
		}

		done = rows == 1
		if !done {
			return nil
		}

		return s.enqueue(ctx, tx, rec.ID, mail.Cancel, token)
	})
	if err == nil && !done {
		back(w, r, token)

		return
	}

	s.changed(w, r, err, Cancelled, rec.ID, token)
}

// movable is the booking of the {token}, its event type (switched off or
// not) and the token; false once it has answered as booking does, 404
// when the event type is gone, or 303 /b/:token when it was cancelled
// (rails booking README).
func (s *site) movable(w http.ResponseWriter, r *http.Request) (record, availability.Offering, string, bool) {
	rec, token, ok := s.booking(w, r)
	if !ok {
		return rec, availability.Offering{}, token, false
	}

	offering, found, err := s.hours.EventTypeByID(r.Context(), rec.EventTypeID)

	switch {
	case err != nil:
		failed(w)
	case !found:
		//nolint:contextcheck // problem renders with the request's context.
		problem(w, r, http.StatusNotFound, notFoundMessage)
	case rec.cancelled():
		back(w, r, token)
	default:
		return rec, offering, token, true
	}

	return rec, offering, token, false
}

// rescheduleForm is GET /b/:token/reschedule: the slot page of the
// booking's event type in the tz param's zone, else the booking's, its
// own slot counted free.
func (s *site) rescheduleForm(w http.ResponseWriter, r *http.Request) {
	rec, offering, token, ok := s.movable(w, r)
	if !ok {
		return
	}

	zone, named := zoneNamed(r.FormValue("tz"))
	if !named {
		zone = s.zoneOr(rec.TZ)
	}

	o := openings{offering: offering, zone: zone, skip: rec.ID}

	week, err := s.weekOf(r.Context(), o, firstOf(r.FormValue("week"), zone, s.now()))
	if err != nil {
		failed(w)

		return
	}

	//nolint:contextcheck // a templ component takes its context at Render, inside render.
	render(w, r, http.StatusOK, reschedulePage(week, token))
}

// reschedule is POST /b/:token/reschedule with `start_at`: 303
// /b/:token, 409 when not free (booking:V2) or taken meanwhile
// (booking:V1), 422 for a start that is not ISO 8601, 503 when the fake
// Google fails (.:V5). Same length and buffers, SEQUENCE + 1; the move
// and its notice job commit together, the job moves the event and mails
// (.:V7).
func (s *site) reschedule(w http.ResponseWriter, r *http.Request) {
	rec, offering, token, ok := s.movable(w, r)
	if !ok {
		return
	}

	start, valid := startTime(r.PostFormValue("start_at"))
	if !valid {
		//nolint:contextcheck // problem renders with the request's context.
		problem(w, r, http.StatusUnprocessableEntity, startAtMessage)

		return
	}

	isFree, err := s.free(r.Context(), openings{offering: offering, zone: s.zoneOr(rec.TZ), skip: rec.ID}, start)
	//nolint:contextcheck // problem renders with the request's context.
	if !s.placeable(w, r, isFree, err) {
		return
	}

	moved, err := s.move(r.Context(), rec, start, token)
	if err == nil && !moved {
		back(w, r, token)

		return
	}

	s.changed(w, r, err, Rescheduled, rec.ID, token)
}

// move moves the booking to start, with its reschedule job, in one
// transaction whose first statements lock the dates of its old and new
// padded ranges (root B8); false when it was cancelled meanwhile and
// nothing moved.
func (s *site) move(ctx context.Context, rec record, start time.Time, token string) (bool, error) {
	moved := false
	id := rec.ID
	shift := start.Sub(rec.StartAt)
	to := slots.Interval{Start: rec.Padded.Start.Add(shift), End: rec.Padded.End.Add(shift)}

	err := s.inTx(ctx, func(ctx context.Context, tx pgx.Tx) error {
		err := lockDays(ctx, tx, rec.Padded, to)
		if err != nil {
			return err
		}

		rows, err := queries.New(tx).MoveBooking(ctx, queries.MoveBookingParams{
			StartAt: start, Now: s.now().UTC(), ID: id,
		})
		if err != nil {
			return fmt.Errorf("booking: move: %w", err)
		}

		moved = rows == 1
		if !moved {
			return nil // cancelled meanwhile: nothing moves.
		}

		return s.enqueue(ctx, tx, id, mail.Reschedule, token)
	})

	return moved, err
}
