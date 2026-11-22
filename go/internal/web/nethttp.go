package web

import (
	"context"
	"net/http"
	"net/url"

	"github.com/go-chi/chi/v5"
)

// netRequest is a net/http request routed by chi, read as a Request.
type netRequest struct{ r *http.Request }

// NetRequest is r, routed by chi, as a node's handler reads it.
//
//nolint:ireturn // a handler reads any stack's request.
func NetRequest(r *http.Request) Request { return netRequest{r: r} }

func (n netRequest) Context() context.Context { return n.r.Context() }

func (n netRequest) Method() string { return n.r.Method }

func (n netRequest) Path() string { return n.r.URL.Path }

func (n netRequest) Host() string { return n.r.Host }

func (n netRequest) Param(name string) string { return chi.URLParam(n.r, name) }

func (n netRequest) Query(name string) string { return n.r.URL.Query().Get(name) }

func (n netRequest) FormValue(name string) string { return n.r.FormValue(name) }

func (n netRequest) PostFormValue(name string) string { return n.r.PostFormValue(name) }

// PostForm parses the body as net/http's ParseForm does: one that does
// not parse holds no fields.
func (n netRequest) PostForm() url.Values {
	_ = n.r.ParseForm()

	return n.r.PostForm
}

func (n netRequest) Header(name string) string { return n.r.Header.Get(name) }

func (n netRequest) Cookie(name string) string {
	cookie, err := n.r.Cookie(name)
	if err != nil {
		return ""
	}

	return cookie.Value
}

// Write writes reply to w for r: its headers, its status, its body.
func Write(w http.ResponseWriter, r *http.Request, reply Reply) {
	resp := reply.Resolve(r.Context(), r.Method)

	for _, h := range resp.Header {
		w.Header().Set(h.Name, h.Value)
	}

	w.WriteHeader(resp.Status)

	if len(resp.Body) > 0 {
		_, _ = w.Write(resp.Body)
	}
}

// Serve is h as a net/http handler, for chi.
func Serve(h Handler) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) { Write(w, r, h(NetRequest(r))) }
}

// mount puts t's routes on router, under a sub-router at its Prefix.
func mount(router chi.Router, t Table) {
	add := func(r chi.Router) {
		for _, route := range t.Routes {
			r.Method(route.Method, route.Path, Serve(route.Handle))
		}
	}

	if t.Prefix == "" {
		add(router)

		return
	}

	router.Route(t.Prefix, func(r chi.Router) {
		if t.Override {
			r.Use(methodOverride)
		}

		add(r)
	})
}

// methodOverride routes a POST as the method OverrideMethod reads, before
// the sub-router routes it.
func methodOverride(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if method, ok := OverrideMethod(NetRequest(r)); ok {
			r.Method = method
			// chi routes a mounted router by the method its parent matched,
			// not r.Method, so both must change.
			if rctx := chi.RouteContext(r.Context()); rctx != nil {
				rctx.RouteMethod = method
			}
		}

		next.ServeHTTP(w, r)
	})
}
