package reminder

import (
	"calendex/internal/booking"
	"calendex/internal/mail"
	"calendex/internal/testdb"
	"context"
	"errors"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/riverqueue/river"
	"github.com/riverqueue/river/riverdriver/riverpgxv5"
)

func TestTheReminderRunsOnItsOwnQueue(t *testing.T) {
	t.Parallel()

	const want = "reminder"

	opts := Args{}.InsertOpts()
	if (Args{}).Kind() != want || opts.Queue != want || Queue != want || opts.MaxAttempts != 5 ||
		!opts.UniqueOpts.ByArgs {
		t.Fatalf("kind %q, opts %+v; want queue and kind reminder (rails reminder README), 5 attempts, "+
			"one per booking and SEQUENCE (.:V8)", Args{}.Kind(), opts)
	}
}

func TestTheJobMailsTheReminderToBookerAndOwner(t *testing.T) {
	t.Parallel()

	w := newWorld(t)

	err := w.work(Args{ID: bookingID})
	if err != nil || w.mailer.count() != 1 || w.mailer.kinds[0] != mail.Reminder {
		t.Fatalf("Work() = %v, sent %v; want one reminder (.:V8)", err, w.mailer.kinds)
	}
}

func TestTheJobMailsNothingForAStaleBooking(t *testing.T) {
	t.Parallel()

	cases := map[string]func(*world) Args{
		"cancelled since (reminder:V1)": func(w *world) Args {
			w.bookings.cancel()

			return Args{ID: bookingID}
		},
		"rescheduled since (reminder:V2)": func(w *world) Args {
			w.bookings.move(testStart)

			return Args{ID: bookingID}
		},
		"no booking": func(*world) Args { return Args{ID: missingID} },
		"started (.:V8)": func(w *world) Args {
			w.at(testStart)

			return Args{ID: bookingID}
		},
		"gone before its mail is read": func(w *world) Args {
			w.bookings.mailGone = true

			return Args{ID: bookingID}
		},
	}
	for name, stale := range cases {
		w := newWorld(t)

		err := w.work(stale(w))
		if err != nil || w.mailer.count() != 0 {
			t.Errorf("%s: Work() = %v, sent %+v; want nothing", name, err, w.mailer.sent)
		}
	}
}

func TestTheJobReportsEachFailingStepForRiverToRetry(t *testing.T) {
	t.Parallel()

	cases := map[string]func(*world){
		"reminder: find: boom": func(w *world) { w.bookings.findErr = errBoom },
		"reminder: read: boom": func(w *world) { w.bookings.mailErr = errBoom },
		"reminder: mail: boom": func(w *world) { w.mailer.err = errBoom },
	}
	for want, breaks := range cases {
		w := newWorld(t)
		breaks(w)

		err := w.work(Args{ID: bookingID})
		if !errors.Is(err, errBoom) || err.Error() != want {
			t.Errorf("Work() = %v; want %q", err, want)
		}
	}
}

func TestRiverRunsAQueuedReminderThroughTheRegisteredWorker(t *testing.T) {
	t.Parallel()

	pool, _ := testdb.Pool(t)
	w := newWorld(t)
	id := int64(4141)
	// Booked exactly 24 h ahead: due at once.
	now := time.Now()
	w.bookings.bookings[id] = &booked{start: now.Add(Lead)}
	w.at(now)

	workers := river.NewWorkers()
	w.r.AddWorkers(workers)

	jobs, err := river.NewClient(riverpgxv5.New(pool), &river.Config{
		Queues:  map[string]river.QueueConfig{Queue: {MaxWorkers: 1}},
		Workers: workers,
	})
	if err != nil {
		t.Fatal(err)
	}

	done, cancel := jobs.Subscribe(river.EventKindJobCompleted)
	defer cancel()

	err = jobs.Start(t.Context())
	if err != nil {
		t.Fatal(err)
	}

	t.Cleanup(func() { _ = jobs.Stop(context.Background()) })

	inTx(t, pool, true, func(tx pgx.Tx) {
		err := w.r.Schedule(t.Context(), tx, jobs, booking.Event{Name: booking.Booked, ID: id, StartAt: now.Add(Lead)})
		if err != nil {
			t.Fatal(err)
		}
	})

	select {
	case event := <-done:
		if event.Job.Kind != Queue || w.mailer.count() != 1 || w.mailer.sent[0].ID != id {
			t.Fatalf("completed %s, sent %+v; want the reminder for booking %d", event.Job.Kind, w.mailer.sent, id)
		}
	case <-time.After(10 * time.Second):
		t.Fatal("River never completed the reminder")
	}
}
