package booking

import (
	"calendex/internal/booking/queries"
	"context"
	"net/http"
	"time"
)

// listed is one row of the admin list: the booking and its event type's
// name, untitled when the event type is gone.
type listed struct {
	id        int64
	startAt   time.Time
	endAt     time.Time
	title     string
	name      string
	email     string
	cancelled bool
}

// admin is GET /admin (root §I, booking:T4): the bookings ending today
// (UTC, as Rails' Time.current) or later, by start, at most 500,
// cancelled ones marked; times in the owner's zone. Owner only: auth's
// Middleware guards /admin (.:V11).
func (s *site) admin(w http.ResponseWriter, r *http.Request) {
	since := s.now().UTC().Truncate(day)

	rows, err := queries.New(s.db).AdminBookings(r.Context(), since)
	if err != nil {
		failed(w)

		return
	}

	list, err := s.listed(r.Context(), rows)
	if err != nil {
		failed(w)

		return
	}

	//nolint:contextcheck // a templ component takes its context at Render, inside render.
	render(w, r, http.StatusOK, bookingsPage(list, s.hours.TimeZone()))
}

// listed are the rows with their titles, each event type asked once.
func (s *site) listed(ctx context.Context, rows []queries.AdminBookingsRow) ([]listed, error) {
	titles := map[int64]string{}
	list := make([]listed, 0, len(rows))

	for _, row := range rows {
		title, known := titles[row.EventTypeID]
		if !known {
			var err error

			title, err = s.title(ctx, row.EventTypeID)
			if err != nil {
				return nil, err
			}

			titles[row.EventTypeID] = title
		}

		list = append(list, listed{
			id: row.ID, startAt: row.StartAt, endAt: row.EndAt, title: title,
			name: row.Name, email: row.Email, cancelled: row.CancelledAt != nil,
		})
	}

	return list, nil
}
