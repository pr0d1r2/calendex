// Command calendex serves the Go build of the scheduler (go C3, C6): chi
// routes over one pgx pool, with River jobs on that same pool.
package main

import (
	"calendex/internal/auth"
	"calendex/internal/availability"
	"calendex/internal/booking"
	"calendex/internal/calendar"
	"calendex/internal/mail"
	"calendex/internal/reminder"
	"calendex/internal/web"
	"cmp"
	"context"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riverqueue/river"
	"github.com/riverqueue/river/riverdriver/riverpgxv5"
)

const (
	defaultPort     = "3103"
	readTimeout     = 5 * time.Second
	shutdownTimeout = 10 * time.Second
	magicLinkJobs   = 2 // workers on the auth magic-link queue.
	noticeJobs      = 5 // workers on the booking notice queue.
	reminderJobs    = 2 // workers on the reminder queue.
)

// exit ends the process; tests swap it to read the status main gives.
var exit = os.Exit //nolint:gochecknoglobals // the one seam a test swaps to read main's status.

// listen opens the server's socket; a test swaps it for one that fails.
var listen = new(net.ListenConfig).Listen //nolint:gochecknoglobals // the seam a test swaps to fail Serve.

// queues holds one River queue per job kind (go C3); nodes add theirs.
//
//nolint:gochecknoglobals // the job wiring, read once at start.
var queues = map[string]river.QueueConfig{
	auth.MagicLinkQueue: {MaxWorkers: magicLinkJobs},
	booking.NoticeQueue: {MaxWorkers: noticeJobs},
	reminder.Queue:      {MaxWorkers: reminderJobs},
}

func main() {
	exit(run(context.Background(), os.Getenv, os.Stderr))
}

// run serves until ctx ends or a signal arrives and returns the exit status.
func run(ctx context.Context, getenv func(string) string, stderr io.Writer) int {
	ctx, stop := signal.NotifyContext(ctx, os.Interrupt, syscall.SIGTERM)
	defer stop()

	err := serve(ctx, getenv)
	if err != nil {
		_, _ = fmt.Fprintln(stderr, "calendex:", err)

		return 1
	}

	return 0
}

func serve(ctx context.Context, getenv func(string) string) error {
	pool, err := pgxpool.New(ctx, getenv("DATABASE_URL"))
	if err != nil {
		return fmt.Errorf("database: %w", err)
	}
	defer pool.Close()

	built, err := wire(pool, getenv)
	if err != nil {
		return err
	}

	jobs := built.jobs

	listener, err := listen(ctx, "tcp", ":"+cmp.Or(getenv("PORT"), defaultPort))
	if err != nil {
		return fmt.Errorf("listen: %w", err)
	}

	err = jobs.Start(ctx)
	if err != nil {
		_ = listener.Close()

		return fmt.Errorf("jobs: %w", err)
	}

	srv := &http.Server{Handler: router(pool, built), ReadHeaderTimeout: readTimeout}

	return serveUntilDone(ctx, srv, listener, jobs)
}

// serveUntilDone serves on listener until ctx ends or Serve fails, then
// drains open requests and running jobs.
func serveUntilDone(ctx context.Context, srv *http.Server, listener net.Listener, jobs *river.Client[pgx.Tx]) error {
	served := make(chan error, 1)

	go func() { served <- srv.Serve(listener) }()

	var serveErr error

	select {
	case serveErr = <-served:
		serveErr = fmt.Errorf("serve: %w", serveErr)
	case <-ctx.Done():
	}

	// ctx may be done; draining open requests and jobs needs a deadline of its own.
	shutdownCtx, cancel := context.WithTimeout(context.WithoutCancel(ctx), shutdownTimeout)
	defer cancel()

	return errors.Join(serveErr, srv.Shutdown(shutdownCtx), jobs.Stop(shutdownCtx))
}

// nodes are the product nodes wired on one pool, and River with every
// node's workers.
type nodes struct {
	signIn *auth.Auth
	hours  *availability.Availability
	cal    *calendar.Calendar
	book   *booking.Booking
	jobs   *river.Client[pgx.Tx]
}

// router is the shell with every node built so far mounted on it.
func router(pool *pgxpool.Pool, n nodes) http.Handler {
	return web.NewRouter(web.Deps{
		DB: pool, Jobs: n.jobs,
		Middleware: []func(http.Handler) http.Handler{n.signIn.Middleware},
		Routes: []func(chi.Router){
			n.signIn.Routes(n.jobs), n.hours.Routes(), n.cal.Routes(), n.book.Routes(n.jobs),
		},
	})
}

// wire builds the nodes on pool and River with every node's workers.
func wire(pool *pgxpool.Pool, getenv func(string) string) (nodes, error) {
	mailer, err := mail.New(mail.ConfigFromEnv(getenv))
	if err != nil {
		return nodes{}, fmt.Errorf("mail: %w", err)
	}

	// An unknown CALENDEX_TIME_ZONE stops the boot (rails availability README).
	hours, err := availability.New(availability.ConfigFromEnv(getenv), pool)
	if err != nil {
		return nodes{}, err //nolint:wrapcheck // availability names itself in the error.
	}

	n := nodes{signIn: auth.New(auth.ConfigFromEnv(getenv), pool, mailer), hours: hours}
	n.cal = calendar.New(calendar.ConfigFromEnv(getenv), pool)
	n.book = booking.New(booking.ConfigFromEnv(getenv), pool, booking.Deps{Hours: hours, Calendar: n.cal, Mailer: mailer})

	remind := reminder.New(n.book, mailer)

	workers := river.NewWorkers()
	n.signIn.AddWorkers(workers)
	n.book.AddWorkers(workers)
	remind.AddWorkers(workers)

	n.jobs, err = river.NewClient(riverpgxv5.New(pool), &river.Config{Queues: queues, Workers: workers})
	if err != nil {
		return nodes{}, fmt.Errorf("jobs: %w", err)
	}

	// Reminder follows booking's committed changes; booking never names
	// reminder (go/internal C1, rails reminder README).
	remind.Follow(n.book, n.jobs)

	return n, nil
}
