// Package web is the app shell (go C2): the chi router every node mounts
// on, the layout, the vendored htmx, and the transport-neutral request,
// reply and route table both web stacks share (go C7). It names no
// product node.
package web

import (
	"calendex/internal/web/queries"
	"embed"
	"io/fs"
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

// Static is the vendored files, at static/<name>, for a web stack to
// serve under /static/.
func Static() fs.FS { return static }

// Deps is what the shell hands every node: the one pool and River on it,
// plus what cmd/calendex wires in from the nodes, which the shell does
// not name (go C2): middleware on every route, then each node's routes.
type Deps struct {
	DB         *pgxpool.Pool
	Jobs       *river.Client[pgx.Tx]
	Middleware []func(http.Handler) http.Handler
	Tables     []Table
	Routes     []func(chi.Router)
}

// NewRouter routes the root §I paths on chi: every node's table, then
// any chi routes, then /up and /static/.
func NewRouter(deps Deps) http.Handler {
	router := chi.NewRouter()
	router.Use(deps.Middleware...)

	for _, table := range deps.Tables {
		mount(router, table)
	}

	for _, add := range deps.Routes {
		add(router)
	}

	router.Get("/up", Serve(Up(deps.DB)))
	router.Handle("/static/*", http.FileServerFS(static))

	return router
}

// Up answers root §I GET /up: 200 when the database answers, else 503,
// so bench knows when the build is ready.
func Up(db queries.DBTX) Handler {
	return func(req Request) Reply {
		_, err := queries.New(db).Up(req.Context())
		if err != nil {
			return Error(http.StatusServiceUnavailable, "database unreachable")
		}

		return Text(http.StatusOK, "ok\n")
	}
}
