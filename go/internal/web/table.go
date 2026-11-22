package web

import (
	"context"
	"net/http"
	"strings"
)

// Route is one method and path a node answers. Path is in chi's pattern
// syntax, {name} or {name:regexp} for a segment, relative to its Table's
// Prefix; each web stack reads it into its own router.
type Route struct {
	Method string
	Path   string
	Handle Handler
}

// Table is a node's routes, mounted by either web stack (go C7). With a
// Prefix they sit under it as a chi sub-router does: "/" is the prefix
// itself. Override reads the `_method` field first (OverrideMethod).
type Table struct {
	Prefix   string
	Override bool
	Routes   []Route
}

// MethodField is the form field an HTML form sends PATCH and DELETE in,
// as Rails' Rack::MethodOverride reads it (rails availability README).
const MethodField = "_method"

// OverrideMethod is the method a POST whose `_method` field is PATCH,
// PUT or DELETE (any case) is routed as, as Rack::MethodOverride does
// before Rails routes; false for any other request, which keeps its own.
func OverrideMethod(req Request) (string, bool) {
	if req.Method() != http.MethodPost {
		return "", false
	}

	switch method := strings.ToUpper(req.PostFormValue(MethodField)); method {
	case http.MethodPatch, http.MethodPut, http.MethodDelete:
		return method, true
	default:
		return "", false
	}
}

// Pass is what a Gate decided for one request before routing.
type Pass struct {
	// Context is the request's context from here on (the session on it).
	Context context.Context //nolint:containedctx // the gate hands the stack the context to route with, once.
	// Refusal, when set, is answered instead of routing the request.
	Refusal *Reply
	// Cookie is the Set-Cookie value the response carries, "" for none;
	// read once the reply is decided, just before it is written.
	Cookie func() string
}

// Gate runs before routing on every request, whichever web stack carries
// it: the auth node's session, CSRF check and admin guard (auth V3).
// The shell names no product node; cmd/ wires the gate in.
type Gate func(Request) Pass
