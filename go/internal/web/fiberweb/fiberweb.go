// Package fiberweb is the Fiber web stack (go C3, C7): it mounts the
// shell's transport-neutral route tables and gate on a Fiber v3 app, on
// fasthttp's engine, reading and writing its pooled context natively.
// Only cmd/calendex-fiber uses it; no node knows it exists.
package fiberweb

import (
	"calendex/internal/web"
	"calendex/internal/web/queries"
	"context"
	"errors"
	"io/fs"
	"mime"
	"net"
	"net/http"
	"path"
	"time"

	"github.com/gofiber/fiber/v3"
	recoverer "github.com/gofiber/fiber/v3/middleware/recover"
)

// readTimeout bounds reading a request, as chi's server bounds its
// header; fasthttp's keep-alive idle wait defaults to it as well.
const readTimeout = 5 * time.Second

// Deps is what the stack mounts: the pool /up asks, the gate every
// request passes and every node's table.
type Deps struct {
	DB     queries.DBTX
	Gate   web.Gate
	Tables []web.Table
}

// Config is the Fiber app's settings. Fiber's defaults stand but where
// chi's routing differs (go V5, README): case-sensitive and strict
// paths, no HEAD answered by a GET route, no default Content-Type, no
// flash cookie scan, chi's 404 and 405, and a read timeout.
func Config() fiber.Config {
	return fiber.Config{
		StrictRouting:             true,
		CaseSensitive:             true,
		DisableHeadAutoRegister:   true,
		DisableDefaultContentType: true,
		DisableFlashMessages:      true,
		ReadTimeout:               readTimeout,
		ErrorHandler:              errorHandler,
	}
}

// New is the Fiber app serving deps: the gate on every request, then
// /up and /static/, then every table's routes.
func New(deps Deps) *fiber.App {
	app := fiber.New(Config())

	app.Use(recoverer.New())

	if deps.Gate != nil {
		app.Use(gate(deps.Gate))
	}

	app.Get("/up", handle(web.Up(deps.DB)))
	app.Get("/static/*", asset)
	mount(app, deps.Tables)

	return app
}

// errorHandler answers what Fiber's router or a handler returned as chi
// would: a path no route has is net/http's 404 text, a method its route
// lacks an empty 405 (Fiber has set Allow), anything else a 500.
func errorHandler(c fiber.Ctx, err error) error {
	var fe *fiber.Error
	if !errors.As(err, &fe) {
		fe = fiber.ErrInternalServerError
	}

	switch fe.Code {
	case http.StatusNotFound:
		return write(c, web.NotFound())
	case http.StatusMethodNotAllowed:
		c.Status(http.StatusMethodNotAllowed)

		return c.Send(nil) //nolint:wrapcheck // Fiber's own error; nothing handles it further.
	default:
		return write(c, web.Error(fe.Code, http.StatusText(fe.Code)))
	}
}

// asset is GET /static/<name>: the vendored file with its type by
// extension, or 404 as net/http's file server answers.
func asset(c fiber.Ctx) error {
	name := c.Params("*")

	body, err := fs.ReadFile(web.Static(), "static/"+name)
	if err != nil {
		return fiber.ErrNotFound
	}

	c.Set(fiber.HeaderContentType, mime.TypeByExtension(path.Ext(name)))

	return c.Send(body) //nolint:wrapcheck // Fiber's own error, for its error handler.
}

// Server is app as the server internal/app runs: it serves the listener
// it is handed and shuts down within the context's deadline.
type Server struct{ App *fiber.App }

// Serve serves on listener until Shutdown.
func (s Server) Serve(listener net.Listener) error {
	//nolint:wrapcheck // app.Run says "serve:" around it.
	return s.App.Listener(listener, fiber.ListenConfig{DisableStartupMessage: true})
}

// Shutdown stops accepting and waits for open requests until ctx ends.
func (s Server) Shutdown(ctx context.Context) error {
	return s.App.ShutdownWithContext(ctx) //nolint:wrapcheck // app.Run joins it with the jobs' error.
}
