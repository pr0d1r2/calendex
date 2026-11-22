// Package web is the app shell (go C2): the chi router every node mounts
// on and the layout. It names no product node yet.
package web

import (
	"calendex/internal/web/queries"
	"io"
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
	router.Get("/up", up(deps.DB))

	return router
}

// up answers root §I GET /up: 200 when the database answers, else 503,
// so bench knows when the build is ready.
func up(db queries.DBTX) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		_, err := queries.New(db).Up(r.Context())
		if err != nil {
			http.Error(w, "database unreachable", http.StatusServiceUnavailable)

			return
		}

		w.Header().Set("Content-Type", "text/plain; charset=utf-8")
		_, _ = io.WriteString(w, "ok\n")
	}
}
