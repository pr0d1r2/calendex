package availability

import (
	"calendex/internal/auth"
	"calendex/internal/web"
	"net/http"
	"strconv"

	"github.com/a-h/templ"
)

// The admin paths (root §I, rails availability README).
const (
	eventTypesPath = "/admin/event_types"
	rulesPath      = "/admin/availability"
	overridesPath  = "/admin/overrides"
)

// idPath is a row's own path under its list.
const idPath = "/{id}"

// noticeKind is the flash kind each page shows as #notice.
const noticeKind = "notice"

// Routes is the admin pages: /admin/event_types CRUD, /admin/availability
// and /admin/overrides (root §I). auth's Gate guards every /admin path
// and checks CSRF (.:V11); each prefix reads the `_method` field first,
// so a form's POST can PATCH or DELETE (availability:V3).
func (a *Availability) Routes() []web.Table {
	return []web.Table{
		{Prefix: eventTypesPath, Override: true, Routes: []web.Route{
			{Method: http.MethodGet, Path: "/", Handle: a.listEventTypes},
			{Method: http.MethodGet, Path: "/new", Handle: newEventType},
			{Method: http.MethodPost, Path: "/", Handle: a.createEventType},
			{Method: http.MethodGet, Path: "/{id}/edit", Handle: a.editEventType},
			{Method: http.MethodPatch, Path: idPath, Handle: a.updateEventType},
			{Method: http.MethodPut, Path: idPath, Handle: a.updateEventType},
			{Method: http.MethodDelete, Path: idPath, Handle: a.deleteEventType},
		}},
		{Prefix: rulesPath, Override: true, Routes: []web.Route{
			{Method: http.MethodGet, Path: "/", Handle: a.listRules},
			{Method: http.MethodPost, Path: "/", Handle: a.createRule},
			{Method: http.MethodDelete, Path: idPath, Handle: a.deleteRule},
		}},
		{Prefix: overridesPath, Override: true, Routes: []web.Route{
			{Method: http.MethodGet, Path: "/", Handle: a.listOverrides},
			{Method: http.MethodPost, Path: "/", Handle: a.createOverride},
			{Method: http.MethodDelete, Path: idPath, Handle: a.deleteOverride},
		}},
	}
}

// pathID is the {id} of the route; false when it is not a row id.
func pathID(req web.Request) (int64, bool) {
	id, err := strconv.ParseInt(req.Param("id"), 10, 64)

	return id, err == nil && id > 0
}

// back answers 303 to path with message as the next page's flash.
func back(req web.Request, path, message string) web.Reply {
	auth.SetFlash(req.Context(), noticeKind, message)

	return web.Redirect(http.StatusSeeOther, path)
}

// notice is the flash notice the previous request set, shown as #notice
// on whichever page this request renders, as Rails' flash is.
func notice(req web.Request) string { return auth.Flash(req.Context(), noticeKind) }

// render is page with status, rendered in full first so a failed render
// is a 500, not half a page.
func render(status int, page templ.Component) web.Reply {
	return web.Page(status, page, failedText)
}

// failedText is the 500's text for an error the owner cannot fix.
const failedText = "something went wrong"

// failed answers 500 for an error the owner cannot fix from the form.
func failed() web.Reply { return web.Error(http.StatusInternalServerError, failedText) }
