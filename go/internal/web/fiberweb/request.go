package fiberweb

import (
	"calendex/internal/web"
	"context"
	"net/http"
	"net/url"
	"strings"

	"github.com/gofiber/fiber/v3"
)

// request is a Fiber request read as a web.Request, straight off the
// pooled fasthttp context (go C3: no net/http adaptor). Every string it
// hands out is a copy, so nothing a handler keeps points into a buffer
// fasthttp reuses for the next request.
type request struct {
	c    fiber.Ctx
	body url.Values // the parsed body fields, once read.
}

// requestKey holds a request's *request in its locals, so the gate, the
// method reader and the handler parse its body once between them.
type requestKey struct{}

// newRequest is c's request, made on first use.
func newRequest(c fiber.Ctx) *request {
	if r, ok := c.Locals(requestKey{}).(*request); ok {
		return r
	}

	r := &request{c: c}
	c.Locals(requestKey{}, r)

	return r
}

func (r *request) Context() context.Context { return r.c.Context() }

// Method is the method routed by: the request's, or the one the
// `_method` field turned it into (web.OverrideMethod).
func (r *request) Method() string { return strings.Clone(r.c.Method()) }

func (r *request) Path() string { return strings.Clone(r.c.Path()) }

func (r *request) Host() string { return string(r.c.Request().Host()) }

func (r *request) Param(name string) string { return strings.Clone(r.c.Params(name)) }

func (r *request) Query(name string) string {
	return string(r.c.Request().URI().QueryArgs().Peek(name))
}

// FormValue is the body's first value of name, else the URL query's, as
// net/http's FormValue.
func (r *request) FormValue(name string) string {
	if values, ok := r.PostForm()[name]; ok {
		return values[0]
	}

	return r.Query(name)
}

func (r *request) PostFormValue(name string) string { return r.PostForm().Get(name) }

// PostForm is the body's fields, url-encoded or multipart, read as
// net/http reads them: only for POST, PUT and PATCH as sent, whatever
// `_method` turned the request into.
func (r *request) PostForm() url.Values {
	if r.body != nil {
		return r.body
	}

	r.body = url.Values{}

	switch string(r.c.Request().Header.Method()) {
	case http.MethodPost, http.MethodPut, http.MethodPatch:
	default:
		return r.body
	}

	for key, value := range r.c.Request().PostArgs().All() {
		r.body.Add(string(key), string(value))
	}

	form, err := r.c.Request().MultipartForm()
	if err == nil {
		for key, values := range form.Value {
			r.body[key] = append(r.body[key], values...)
		}
	}

	return r.body
}

func (r *request) Header(name string) string { return string(r.c.Request().Header.Peek(name)) }

func (r *request) Cookie(name string) string { return string(r.c.Request().Header.Cookie(name)) }

// write sends reply for c's request: its headers, status and body.
func write(c fiber.Ctx, reply web.Reply) error {
	resp := reply.Resolve(c.Context(), c.Method())

	for _, h := range resp.Header {
		c.Set(h.Name, h.Value)
	}

	c.Status(resp.Status)

	return c.Send(resp.Body) //nolint:wrapcheck // Fiber's own error, for its error handler.
}

// handle is h as a native Fiber handler.
func handle(h web.Handler) fiber.Handler {
	return func(c fiber.Ctx) error { return write(c, h(newRequest(c))) }
}
