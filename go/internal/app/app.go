// Package app wires the product nodes on one pgx pool, with River jobs
// on that same pool, and serves them through a web stack: chi in
// cmd/calendex, Fiber in cmd/calendex-fiber (go C2, C7). Everything
// below HTTP is built here once, so both stacks run the same core.
package app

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
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riverqueue/river"
	"github.com/riverqueue/river/riverdriver/riverpgxv5"
)

const (
	defaultPort     = "3103"
	shutdownTimeout = 10 * time.Second
	magicLinkJobs   = 2 // workers on the auth magic-link queue.
	noticeJobs      = 5 // workers on the booking notice queue.
	mailJobs        = 5 // workers on the booking mail queue.
	reminderJobs    = 2 // workers on the reminder queue.
	// production is CALENDEX_ENV for a real deployment, as RAILS_ENV and
	// MIX_ENV name theirs; unset, development or test is not, and any
	// other value stops the boot.
	production = "production"
)

// minSecret is the shortest CALENDEX_SECRET_KEY production takes: 32
// bytes, as much as the HMAC-SHA256 and AES-256 keys derived from it.
const minSecret = 32

// The boot refusals of .:V11. errNoSecret: each node's fallback, a random
// key per process, would end sessions and strand sealed tokens on every
// restart. errEnv: a typo of production would run as development, its
// cookie not Secure. errShortSecret: a guessable key forges sessions.
var (
	errNoSecret    = errors.New("CALENDEX_SECRET_KEY is required when CALENDEX_ENV=production")
	errEnv         = errors.New("CALENDEX_ENV must be development, test or production, or unset")
	errShortSecret = errors.New("CALENDEX_SECRET_KEY must be at least 32 bytes when CALENDEX_ENV=production")
)

// listen opens the server's socket; a test swaps it for one that fails.
var listen = new(net.ListenConfig).Listen //nolint:gochecknoglobals // the seam a test swaps to fail Serve.

// queues holds one River queue per job kind (go C3); nodes add theirs.
//
//nolint:gochecknoglobals // the job wiring, read once at start; a test swaps it.
var queues = map[string]river.QueueConfig{
	auth.MagicLinkQueue: {MaxWorkers: magicLinkJobs},
	booking.NoticeQueue: {MaxWorkers: noticeJobs},
	booking.MailQueue:   {MaxWorkers: mailJobs},
	reminder.Queue:      {MaxWorkers: reminderJobs},
}

// Server is one web stack serving on a listener until Shut down:
// *http.Server under chi, fiberweb.Server under Fiber.
type Server interface {
	Serve(listener net.Listener) error
	Shutdown(ctx context.Context) error
}

// Stack builds a web stack's server over the pool and the wired nodes.
type Stack func(pool *pgxpool.Pool, n Nodes) Server

// Nodes are the product nodes wired on one pool, and River with every
// node's workers.
type Nodes struct {
	SignIn *auth.Auth
	Hours  *availability.Availability
	Cal    *calendar.Calendar
	Book   *booking.Booking
	Jobs   *river.Client[pgx.Tx]
}

// Tables is every node's routes, for either web stack to mount.
func (n Nodes) Tables() []web.Table {
	tables := []web.Table{n.SignIn.Routes(n.Jobs)}
	tables = append(tables, n.Hours.Routes()...)

	return append(tables, n.Cal.Routes(), n.Book.Routes(n.Jobs))
}

// Run serves stack until ctx ends or a signal arrives and returns the
// exit status; a failure is said on stderr.
func Run(ctx context.Context, getenv func(string) string, stderr io.Writer, stack Stack) int {
	ctx, stop := signal.NotifyContext(ctx, os.Interrupt, syscall.SIGTERM)
	defer stop()

	err := serve(ctx, getenv, stack)
	if err != nil {
		_, _ = fmt.Fprintln(stderr, "calendex:", err)

		return 1
	}

	return 0
}

// checkEnv refuses a CALENDEX_ENV the build does not know and, in
// production, a missing or short CALENDEX_SECRET_KEY (.:V11).
func checkEnv(getenv func(string) string) error {
	secret := getenv("CALENDEX_SECRET_KEY")

	switch env := getenv("CALENDEX_ENV"); {
	case env != production && env != "" && env != "development" && env != "test":
		return fmt.Errorf("%w; got %q", errEnv, env)
	case env != production:
		return nil
	case secret == "":
		return errNoSecret
	case len(secret) < minSecret:
		return errShortSecret
	default:
		return nil
	}
}

func serve(ctx context.Context, getenv func(string) string, stack Stack) error {
	err := checkEnv(getenv)
	if err != nil {
		return err
	}

	pool, err := pgxpool.New(ctx, getenv("DATABASE_URL"))
	if err != nil {
		return fmt.Errorf("database: %w", err)
	}
	defer pool.Close()

	built, err := Wire(pool, getenv)
	if err != nil {
		return err
	}

	listener, err := listen(ctx, "tcp", ":"+cmp.Or(getenv("PORT"), defaultPort))
	if err != nil {
		return fmt.Errorf("listen: %w", err)
	}

	err = built.Jobs.Start(ctx)
	if err != nil {
		_ = listener.Close()

		return fmt.Errorf("jobs: %w", err)
	}

	return serveUntilDone(ctx, stack(pool, built), listener, built.Jobs)
}

// serveUntilDone serves on listener until ctx ends or Serve fails, then
// drains open requests and running jobs.
func serveUntilDone(ctx context.Context, srv Server, listener net.Listener, jobs *river.Client[pgx.Tx]) error {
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

// Wire builds the nodes on pool and River with every node's workers.
func Wire(pool *pgxpool.Pool, getenv func(string) string) (Nodes, error) {
	mailer, err := mail.New(mail.ConfigFromEnv(getenv))
	if err != nil {
		return Nodes{}, fmt.Errorf("mail: %w", err)
	}

	// An unknown CALENDEX_TIME_ZONE stops the boot (rails availability README).
	hours, err := availability.New(availability.ConfigFromEnv(getenv), pool)
	if err != nil {
		return Nodes{}, err //nolint:wrapcheck // availability names itself in the error.
	}

	n := Nodes{SignIn: auth.New(auth.ConfigFromEnv(getenv), pool, mailer), Hours: hours}
	n.Cal = calendar.New(calendar.ConfigFromEnv(getenv), pool)
	n.Book = booking.New(booking.ConfigFromEnv(getenv), pool, booking.Deps{Hours: hours, Calendar: n.Cal, Mailer: mailer})

	remind := reminder.New(n.Book)

	workers := river.NewWorkers()
	n.SignIn.AddWorkers(workers)
	n.Book.AddWorkers(workers)
	remind.AddWorkers(workers)

	n.Jobs, err = river.NewClient(riverpgxv5.New(pool), &river.Config{Queues: queues, Workers: workers})
	if err != nil {
		return Nodes{}, fmt.Errorf("jobs: %w", err)
	}

	// The notice queues its mail on River.
	n.Book.UseJobs(n.Jobs)

	// Reminder follows booking's changes in their transaction; booking never names
	// reminder (go/internal C1, rails reminder README).
	remind.Follow(n.Book, n.Jobs)

	return n, nil
}
