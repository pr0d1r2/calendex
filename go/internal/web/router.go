// Package web is the app shell (go C2): the chi router every node mounts
// on, the layout and the vendored htmx. It names no product node yet.
package web

import (
	"calendex/internal/web/queries"
	"embed"
	"io"
	"net/http"

	"github.com/go-chi/chi/v5"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riverqueue/river"
)

// static holds the vendored htmx (go C3), served from the app itself;
// static/README.md records its source and hash and is not embedded.
//
//go:embed static/*.js
var static embed.FS

// Deps is what the shell hands every node: the one pool and River on it,
// plus what cmd/calendex wires in from the nodes, which the shell does
// not name (go C2): middleware on every route, then each node's routes.
type Deps struct {
	DB         *pgxpool.Pool
	Jobs       *river.Client[pgx.Tx]
	Middleware []func(http.Handler) http.Handler
	Routes     []func(chi.Router)
}

// NewRouter routes the root §I paths built so far.
func NewRouter(deps Deps) http.Handler {
	router := chi.NewRouter()
	router.Use(deps.Middleware...)

	for _, mount := range deps.Routes {
		mount(router)
	}

	router.Get("/up", up(deps.DB))
	router.Handle("/static/*", http.FileServerFS(static))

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
