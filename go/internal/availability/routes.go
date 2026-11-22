package availability

import (
	"bytes"
	"calendex/internal/auth"
	"net/http"
	"strconv"
	"strings"

	"github.com/a-h/templ"
	"github.com/go-chi/chi/v5"
)

// The admin paths (root §I, rails availability README).
const (
	eventTypesPath = "/admin/event_types"
	rulesPath      = "/admin/availability"
	overridesPath  = "/admin/overrides"
)

// methodField is the form field an HTML form sends PATCH and DELETE in,
// as Rails' Rack::MethodOverride reads it (rails availability README).
const methodField = "_method"

// noticeKind is the flash kind each page shows as #notice.
const noticeKind = "notice"

// Routes mounts the admin pages: /admin/event_types CRUD,
// /admin/availability and /admin/overrides (root §I). auth's Middleware
// guards every /admin path and checks CSRF (.:V11); each prefix here
// reads the `_method` field first, so a form's POST can PATCH or DELETE.
func (a *Availability) Routes() func(chi.Router) {
	return func(router chi.Router) {
		router.Route(eventTypesPath, func(r chi.Router) {
			r.Use(methodOverride)
			r.Get("/", a.listEventTypes)
			r.Get("/new", a.newEventType)
			r.Post("/", a.createEventType)
			r.Get("/{id}/edit", a.editEventType)
			r.Patch("/{id}", a.updateEventType)
			r.Put("/{id}", a.updateEventType)
			r.Delete("/{id}", a.deleteEventType)
		})
		router.Route(rulesPath, func(r chi.Router) {
			r.Use(methodOverride)
			r.Get("/", a.listRules)
			r.Post("/", a.createRule)
			r.Delete("/{id}", a.deleteRule)
		})
		router.Route(overridesPath, func(r chi.Router) {
			r.Use(methodOverride)
			r.Get("/", a.listOverrides)
			r.Post("/", a.createOverride)
			r.Delete("/{id}", a.deleteOverride)
		})
	}
}

// methodOverride turns a POST whose `_method` field is PATCH, PUT or
// DELETE (any case) into that method before the prefix routes it, as
// Rack::MethodOverride does before Rails routes; any other POST stays one.
func methodOverride(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method == http.MethodPost {
			switch method := strings.ToUpper(r.PostFormValue(methodField)); method {
			case http.MethodPatch, http.MethodPut, http.MethodDelete:
				r.Method = method
				// chi routes a mounted router by the method its parent
				// matched, not r.Method, so both must change.
				if rctx := chi.RouteContext(r.Context()); rctx != nil {
					rctx.RouteMethod = method
				}
			}
		}

		next.ServeHTTP(w, r)
	})
}

// pathID is the {id} of the route; false when it is not a row id.
func pathID(r *http.Request) (int64, bool) {
	id, err := strconv.ParseInt(chi.URLParam(r, "id"), 10, 64)

	return id, err == nil && id > 0
}

// back answers 303 to path with message as the next page's flash.
func back(w http.ResponseWriter, r *http.Request, path, message string) {
	auth.SetFlash(r.Context(), noticeKind, message)
	http.Redirect(w, r, path, http.StatusSeeOther)
}

// notice is the flash notice the previous request set, shown as #notice
// on whichever page this request renders, as Rails' flash is.
func notice(r *http.Request) string { return auth.Flash(r.Context(), noticeKind) }

// render writes page with status, rendered in full first so a failed
// render is a 500, not half a page.
func render(w http.ResponseWriter, r *http.Request, status int, page templ.Component) {
	var body bytes.Buffer

	err := page.Render(r.Context(), &body)
	if err != nil {
		failed(w)

		return
	}

	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	w.WriteHeader(status)
	_, _ = w.Write(body.Bytes())
}

// failed answers 500 for an error the owner cannot fix from the form.
func failed(w http.ResponseWriter) {
	http.Error(w, "something went wrong", http.StatusInternalServerError)
}
