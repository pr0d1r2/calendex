// Package web is the app shell (go C2): the chi router every node mounts
// on and the layout. It names no product node yet.
package web

import (
	"net/http"

	"github.com/go-chi/chi/v5"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riverqueue/river"
)

// Deps is what the shell hands every node: the one pool and River on it.
type Deps struct {
	DB   *pgxpool.Pool
	Jobs *river.Client[pgx.Tx]
}

// NewRouter routes the root §I paths built so far.
func NewRouter(deps Deps) http.Handler {
	router := chi.NewRouter()

	_ = deps

	return router
}
