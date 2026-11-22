// Command calendex-fiber serves the Go build of the scheduler on Fiber
// v3 over fasthttp (root C1 `go-fiber`, go C3, C6): the same nodes
// internal/app wires for cmd/calendex, behind the same auth gate, on
// port 3104. One process, no prefork (go C6, internal/web/README.md).
package main

import (
	"calendex/internal/app"
	"calendex/internal/web/fiberweb"
	"cmp"
	"context"
	"os"

	"github.com/jackc/pgx/v5/pgxpool"
)

// defaultPort is go-fiber's root §I port when PORT is unset.
const defaultPort = "3104"

// exit ends the process; tests swap it to read the status main gives.
var exit = os.Exit //nolint:gochecknoglobals // the one seam a test swaps to read main's status.

func main() {
	exit(app.Run(context.Background(), withPort(os.Getenv), os.Stderr, stack))
}

// withPort is getenv with PORT defaulting to 3104, so the server and the
// links the nodes mail both use go-fiber's port.
func withPort(getenv func(string) string) func(string) string {
	return func(key string) string {
		if key == "PORT" {
			return cmp.Or(getenv(key), defaultPort)
		}

		return getenv(key)
	}
}

// stack is the Fiber web stack over the nodes, auth's gate first.
//
//nolint:ireturn // an app.Stack, which app.Run serves.
func stack(pool *pgxpool.Pool, n app.Nodes) app.Server {
	return fiberweb.Server{App: fiberweb.New(fiberweb.Deps{DB: pool, Gate: n.SignIn.Gate, Tables: n.Tables()})}
}
