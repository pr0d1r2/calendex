// Command calendex serves the Go build of the scheduler (go C3, C6): chi
// routes over one pgx pool, with River jobs on that same pool.
package main

import (
	"calendex/internal/web"
	"cmp"
	"context"
	"fmt"
	"io"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riverqueue/river"
	"github.com/riverqueue/river/riverdriver/riverpgxv5"
)

const (
	defaultPort     = "3103"
	readTimeout     = 5 * time.Second
	shutdownTimeout = 10 * time.Second
)

// exit ends the process; tests swap it to read the status main gives.
var exit = os.Exit //nolint:gochecknoglobals // the one seam a test swaps to read main's status.

// queues holds one River queue per job kind (go C3); nodes add theirs.
var queues = map[string]river.QueueConfig{} //nolint:gochecknoglobals // the job wiring, read once at start.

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

	jobs, err := river.NewClient(riverpgxv5.New(pool), &river.Config{
		Queues:  queues,
		Workers: river.NewWorkers(),
	})
	if err != nil {
		return fmt.Errorf("jobs: %w", err)
	}

	srv := &http.Server{
		Addr:              ":" + cmp.Or(getenv("PORT"), defaultPort),
		Handler:           web.NewRouter(web.Deps{DB: pool, Jobs: jobs}),
		ReadHeaderTimeout: readTimeout,
	}

	listened := make(chan error, 1)

	go func() { listened <- srv.ListenAndServe() }()

	select {
	case err := <-listened:
		return fmt.Errorf("listen: %w", err)
	case <-ctx.Done():
		// ctx is done; draining open requests needs a deadline of its own.
		shutdownCtx, cancel := context.WithTimeout(context.WithoutCancel(ctx), shutdownTimeout)
		defer cancel()

		return srv.Shutdown(shutdownCtx) //nolint:wrapcheck // net/http's own error, said as is.
	}
}
