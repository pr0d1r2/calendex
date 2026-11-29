package booking

import (
	"calendex/internal/availability"
	"calendex/internal/booking/queries"
	"calendex/internal/mail"
	"calendex/internal/slots"
	"calendex/internal/web"
	"context"
	"errors"
	"fmt"
	"net/http"
	"time"

	"github.com/jackc/pgx/v5"
)

// booking is the booking of the {token} (its SHA-256, .:V9) and the
// token; else false and the answer: 404 for an unknown token, 410 once
// the booking started (booking:V4), or 500.
func (s *site) booking(req web.Request) (record, string, web.Reply, bool) {
	token := req.Param("token")

	rec, ok, err := s.byToken(req.Context(), token)

	switch {
	case err != nil:
		return rec, token, failed(), false
	case !ok:
		return rec, token, problem(http.StatusNotFound, notFoundMessage), false
	case rec.started(s.now()):
		return rec, token, problem(http.StatusGone, goneMessage), false
	default:
		return rec, token, web.Reply{}, true
	}
}

// back answers 303 to the booking's page; a {token} holds no slash, so
// the target is always this site's /b/ path.
func back(token string) web.Reply { return web.Redirect(http.StatusSeeOther, "/b/"+token) }

// confirmation is GET /b/:token (root §I): the booking, with cancel and
// reschedule while it is active, or that it was cancelled.
func (s *site) confirmation(req web.Request) web.Reply {
	rec, token, refusal, ok := s.booking(req)
	if !ok {
		return refusal
	}

	title, err := s.title(req.Context(), rec.EventTypeID)
	if err != nil {
		return failed()
	}

	return render(http.StatusOK, confirmationPage(rec, title, token, s.zoneOr(rec.TZ)))
}

// cancel is POST /b/:token/cancel (root §I): cancels, 303 /b/:token. The
// cancel and its notice job commit together; the job deletes the event
// and mails METHOD:CANCEL (.:V7). A second cancel changes nothing and
// mails nothing (rails booking README).
func (s *site) cancel(req web.Request) web.Reply {
	rec, token, refusal, ok := s.booking(req)
	if !ok {
		return refusal
	}

	err := s.inTx(req.Context(), func(ctx context.Context, tx pgx.Tx) error {
		rows, err := queries.New(tx).CancelBooking(ctx, queries.CancelBookingParams{
			Now: s.now().UTC(), ID: rec.ID,
		})
		if err != nil {
			return fmt.Errorf("booking: cancel: %w", err)
		}

		if rows == 0 {
			return nil // cancelled already: nothing changes.
		}

		err = s.enqueue(ctx, tx, rec.ID, mail.Cancel, token)
		if err != nil {
			return err
		}

		return s.announce(ctx, tx, Event{
			Name: Cancelled, ID: rec.ID, StartAt: rec.StartAt, Sequence: int(rec.Sequence),
		})
	})

	return s.changed(err, token)
}

// movable is the booking of the {token}, its event type (switched off or
// not) and the token; else false and the answer booking gives, 404 when
// the event type is gone, or 303 /b/:token when it was cancelled (rails
// booking README).
func (s *site) movable(req web.Request) (record, availability.Offering, string, web.Reply, bool) {
	rec, token, refusal, ok := s.booking(req)
	if !ok {
		return rec, availability.Offering{}, token, refusal, false
	}

	offering, found, err := s.hours.EventTypeByID(req.Context(), rec.EventTypeID)

	switch {
	case err != nil:
		return rec, offering, token, failed(), false
	case !found:
		return rec, offering, token, problem(http.StatusNotFound, notFoundMessage), false
	case rec.cancelled():
		return rec, offering, token, back(token), false
	default:
		return rec, offering, token, web.Reply{}, true
	}
}

// rescheduleForm is GET /b/:token/reschedule: the slot page of the
// booking's event type in the tz param's zone, else the booking's, its
// own slot counted free.
func (s *site) rescheduleForm(req web.Request) web.Reply {
	rec, offering, token, refusal, ok := s.movable(req)
	if !ok {
		return refusal
	}

	zone, named := zoneNamed(req.FormValue("tz"))
	if !named {
		zone = s.zoneOr(rec.TZ)
	}

	o := openings{offering: offering, zone: zone, skip: rec.ID}

	week, err := s.weekOf(req.Context(), o, firstOf(req.FormValue("week"), zone, s.now()))
	if err != nil {
		return failed()
	}

	return render(http.StatusOK, reschedulePage(week, token))
}

// reschedule is POST /b/:token/reschedule with `start_at`: 303
// /b/:token, 409 when not free (booking:V2) or taken meanwhile
// (booking:V1), 422 for a start that is not ISO 8601, 503 when the fake
// Google fails (.:V5). Same length and buffers, SEQUENCE + 1; the move
// and its notice job commit together, the job moves the event and mails
// (.:V7).
func (s *site) reschedule(req web.Request) web.Reply {
	rec, offering, token, refusal, ok := s.movable(req)
	if !ok {
		return refusal
	}

	start, valid := startTime(req.PostFormValue("start_at"))
	if !valid {
		return problem(http.StatusUnprocessableEntity, startAtMessage)
	}

	isFree, err := s.free(req.Context(), openings{offering: offering, zone: s.zoneOr(rec.TZ), skip: rec.ID}, start)
	if refusal, ok := placeable(isFree, err); !ok {
		return refusal
	}

	_, err = s.move(req.Context(), rec, start, token)

	return s.changed(err, token)
}

// move moves the booking to start, with its reschedule job and what the
// listeners queue (the reminder, .:V8), in one transaction whose first
// statements lock the dates of its old and new padded ranges (root B8);
// false when it was cancelled meanwhile and nothing moved.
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

		sequence, err := queries.New(tx).MoveBooking(ctx, queries.MoveBookingParams{
			StartAt: start, Now: s.now().UTC(), ID: id,
		})
		if errors.Is(err, pgx.ErrNoRows) {
			return nil // cancelled meanwhile: nothing moves.
		}

		if err != nil {
			return fmt.Errorf("booking: move: %w", err)
		}

		moved = true

		err = s.enqueue(ctx, tx, id, mail.Reschedule, token)
		if err != nil {
			return err
		}

		return s.announce(ctx, tx, Event{Name: Rescheduled, ID: id, StartAt: start, Sequence: int(sequence)})
	})

	return moved, err
}
