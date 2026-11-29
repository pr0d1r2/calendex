package web

import (
	"bytes"
	"context"
	"html"
	"net/http"
	"net/url"

	"github.com/a-h/templ"
)

// Request is one request as a node's handler reads it, whichever web
// stack carries it (go C7): net/http under chi, fasthttp under Fiber.
// Each read means what its net/http namesake means.
//
//nolint:interfacebloat // the reads of a request the nodes and the gate make, one per net/http namesake.
type Request interface {
	Context() context.Context
	Method() string
	Path() string
	Host() string
	// Param is the route's {name} segment, "" when the route has none.
	Param(name string) string
	// Query is the first value of name in the URL query.
	Query(name string) string
	// FormValue is the first value of name, the body's before the URL's.
	FormValue(name string) string
	// PostFormValue is the first value of name in the body only.
	PostFormValue(name string) string
	// PostForm is every url-encoded body field.
	PostForm() url.Values
	Header(name string) string
	// Cookie is the value of the named cookie, "" when none came.
	Cookie(name string) string
}

// Handler answers one request; the web stack writes its Reply.
type Handler func(Request) Reply

// kind says what a Reply writes.
type kind int

const (
	pageKind kind = iota
	errorKind
	redirectKind
	textKind
	fileKind
)

// Reply is what a handler answers, written the same by every web stack
// (go V5): a page, an error text, a redirect or a plain text.
type Reply struct {
	kind     kind
	status   int
	page     templ.Component
	text     string // error or plain body; a page's 500 text; a redirect's target; a file's type.
	failText string
	body     []byte // a file's bytes.
}

// Page is page with status, rendered in full first so a failed render is
// a 500 with failText, not half a page.
func Page(status int, page templ.Component, failText string) Reply {
	return Reply{kind: pageKind, status: status, page: page, failText: failText}
}

// Error is text with status, as net/http's http.Error writes it.
func Error(status int, text string) Reply { return Reply{kind: errorKind, status: status, text: text} }

// NotFound is net/http's http.NotFound: 404 "404 page not found".
func NotFound() Reply { return Error(http.StatusNotFound, "404 page not found") }

// Redirect is status to location, as net/http's http.Redirect writes it.
func Redirect(status int, location string) Reply {
	return Reply{kind: redirectKind, status: status, text: location}
}

// File is body with status and its Content-Type, nothing else.
func File(status int, contentType string, body []byte) Reply {
	return Reply{kind: fileKind, status: status, text: contentType, body: body}
}

// Text is body as plain text with status, nothing else.
func Text(status int, body string) Reply { return Reply{kind: textKind, status: status, text: body} }

// Status is the status the reply was made with; a page that fails to
// render still answers 500 when written.
func (r Reply) Status() int { return r.status }

// Location is a redirect's target, "" for any other reply.
func (r Reply) Location() string {
	if r.kind != redirectKind {
		return ""
	}

	return r.text
}

// Header is one response header line.
type Header struct{ Name, Value string }

// Response is a Reply made concrete for one request: what each web stack
// copies onto the wire, so both send the same bytes (go V5).
type Response struct {
	Status int
	Header []Header
	Body   []byte
}

// The content types a reply sends, and the header that names them.
const (
	htmlType    = "text/html; charset=utf-8"
	plainType   = "text/plain; charset=utf-8"
	contentType = "Content-Type"
)

// Resolve is the response r makes for a request with method; a page
// renders with ctx.
func (r Reply) Resolve(ctx context.Context, method string) Response {
	switch r.kind {
	case pageKind:
		var body bytes.Buffer

		err := r.page.Render(ctx, &body)
		if err != nil {
			return Error(http.StatusInternalServerError, r.failText).Resolve(ctx, method)
		}

		return Response{Status: r.status, Header: []Header{{contentType, htmlType}}, Body: body.Bytes()}
	case errorKind:
		return Response{Status: r.status, Header: []Header{
			{contentType, plainType}, {"X-Content-Type-Options", "nosniff"},
		}, Body: []byte(r.text + "\n")}
	case redirectKind:
		return redirect(r.status, r.text, method)
	case fileKind:
		return Response{Status: r.status, Header: []Header{{contentType, r.text}}, Body: r.body}
	case textKind:
	}

	return Response{Status: r.status, Header: []Header{{contentType, plainType}}, Body: []byte(r.text)}
}

// redirect is http.Redirect's response for a path or absolute URL: an
// HTML type for GET and HEAD, a link body for GET only.
func redirect(status int, location, method string) Response {
	resp := Response{Status: status, Header: []Header{{"Location", location}}}

	if method == http.MethodGet || method == http.MethodHead {
		resp.Header = append(resp.Header, Header{contentType, htmlType})
	}

	if method == http.MethodGet {
		resp.Body = []byte("<a href=\"" + html.EscapeString(location) + "\">" + http.StatusText(status) + "</a>.\n\n")
	}

	return resp
}
