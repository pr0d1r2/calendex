// Command calendex serves the Go build of the scheduler on chi over
// net/http (go C3, C6): the nodes internal/app wires, behind auth's gate.
package main

import (
	"calendex/internal/app"
	"calendex/internal/web"
	"context"
	"net/http"
	"os"

	"github.com/jackc/pgx/v5/pgxpool"
)

// exit ends the process; tests swap it to read the status main gives.
var exit = os.Exit //nolint:gochecknoglobals // the one seam a test swaps to read main's status.

func main() {
	exit(app.Run(context.Background(), os.Getenv, os.Stderr, stack))
}

// stack is the chi web stack: net/http's server over the router.
//
//nolint:ireturn // an app.Stack, which app.Run serves.
func stack(pool *pgxpool.Pool, n app.Nodes) app.Server {
	return &http.Server{
		Handler: router(pool, n), ReadHeaderTimeout: web.ReadTimeout, ReadTimeout: web.ReadTimeout,
		WriteTimeout: web.WriteTimeout, IdleTimeout: web.IdleTimeout,
	}
}

// router is the shell with every node mounted on it, behind auth's gate.
func router(pool *pgxpool.Pool, n app.Nodes) http.Handler {
	return web.NewRouter(web.Deps{
		DB: pool, Jobs: n.Jobs,
		Middleware: []func(http.Handler) http.Handler{n.SignIn.Middleware},
		Tables:     n.Tables(),
	})
}
