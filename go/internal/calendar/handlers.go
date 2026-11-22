package calendar

import (
	"bytes"
	"calendex/internal/auth"
	"crypto/rand"
	"crypto/subtle"
	"encoding/base64"
	"errors"
	"net/http"

	"github.com/a-h/templ"
	"github.com/go-chi/chi/v5"
)

// StateKey is the session value holding the OAuth state the callback
// checks (calendar:V1, .:V10), the Rails session key.
const StateKey = "calendar_oauth_state"

// stateBytes is the state's randomness: 256 bits, as Rails'
// SecureRandom.urlsafe_base64(32).
const stateBytes = 32

// Flash kinds, shown as #calendar-notice and #calendar-alert.
const (
	noticeKind = "notice"
	alertKind  = "alert"
)

// The page text, the Rails locale's words (rails calendar config/locales).
const (
	connectedNotice    = "Google Calendar connected."
	failedAlert        = "Google did not connect the calendar. Try again."
	stateAlert         = "That Google consent did not start from this session. Connect again."
	disconnectedNotice = "Google Calendar disconnected."
)

// Routes mounts GET /admin/calendar, GET /admin/calendar/connect, POST
// /admin/calendar/disconnect and GET /oauth/callback (root §I, calendar
// §I). auth.Middleware guards the /admin paths and checks CSRF; the
// callback sits behind the owner session too, since the state it checks
// lives there (.:V11).
func (c *Calendar) Routes() func(chi.Router) {
	return func(router chi.Router) {
		router.Get("/admin/calendar", c.show)
		router.Get("/admin/calendar/connect", c.connect)
		router.Post("/admin/calendar/disconnect", c.disconnect)
		router.With(auth.RequireOwner).Get("/oauth/callback", c.callback)
	}
}

// show is GET /admin/calendar: connected or not, and the button for the
// other.
func (c *Calendar) show(w http.ResponseWriter, r *http.Request) {
	ctx := r.Context()
	c.page(w, r, http.StatusOK, auth.Flash(ctx, noticeKind), auth.Flash(ctx, alertKind))
}

// connect is GET /admin/calendar/connect: 302 to Google's consent with a
// fresh random state bound to this session. A login_hint is passed on.
func (c *Calendar) connect(w http.ResponseWriter, r *http.Request) {
	state := newState()
	auth.SetValue(r.Context(), StateKey, state)
	http.Redirect(w, r, c.authorizeURL(state, r.URL.Query().Get("login_hint")), http.StatusFound)
}

// callback is GET /oauth/callback?code&state: a matching state stores the
// tokens of the code and answers 303 /admin/calendar; a missing or other
// state is 400 with the page, and the code is never exchanged
// (calendar:V1). A refused exchange stores nothing and says so.
func (c *Calendar) callback(w http.ResponseWriter, r *http.Request) {
	ctx := r.Context()
	query := r.URL.Query()

	if !stateMatches(r, query.Get("state")) {
		c.page(w, r, http.StatusBadRequest, "", stateAlert)

		return
	}

	tok, err := c.exchange(ctx, query.Get(fieldCode))
	if err == nil {
		err = c.store(ctx, tok)
	}

	switch {
	case err == nil:
		auth.SetFlash(ctx, noticeKind, connectedNotice)
	case errors.Is(err, ErrGoogle):
		auth.SetFlash(ctx, alertKind, failedAlert)
	default:
		http.Error(w, "could not store the calendar credential", http.StatusInternalServerError)

		return
	}

	http.Redirect(w, r, "/admin/calendar", http.StatusSeeOther)
}

// disconnect is POST /admin/calendar/disconnect (CSRF-checked by
// auth.Middleware): revokes the refresh token at Google when it can and
// forgets the tokens whatever Google answers, 303 /admin/calendar.
func (c *Calendar) disconnect(w http.ResponseWriter, r *http.Request) {
	ctx := r.Context()

	// Best effort: a credential that cannot be read, or a Google failure,
	// must not keep the owner connected.
	if cred, _ := c.current(ctx); cred != nil {
		_ = c.revoke(ctx, cred.refreshToken)
	}

	err := c.forget(ctx)
	if err != nil {
		http.Error(w, "could not delete the calendar credential", http.StatusInternalServerError)

		return
	}

	auth.SetFlash(ctx, noticeKind, disconnectedNotice)
	http.Redirect(w, r, "/admin/calendar", http.StatusSeeOther)
}

// page renders the calendar page with status and this render's flashes.
func (c *Calendar) page(w http.ResponseWriter, r *http.Request, status int, notice, alert string) {
	connected, err := c.Connected(r.Context())
	if err != nil {
		http.Error(w, "could not read the calendar credential", http.StatusInternalServerError)

		return
	}

	//nolint:contextcheck // a templ component takes its context at Render, inside render.
	render(w, r, status, Page(connected, notice, alert))
}

// stateMatches reports whether sent equals the state this session issued,
// compared in constant time; the issued one is used up either way.
func stateMatches(r *http.Request, sent string) bool {
	issued := auth.Value(r.Context(), StateKey)
	auth.SetValue(r.Context(), StateKey, "")

	return issued != "" && subtle.ConstantTimeCompare([]byte(issued), []byte(sent)) == 1
}

// newState is a URL-safe, unpadded base64 state of stateBytes random bytes.
func newState() string {
	raw := make([]byte, stateBytes)
	_, _ = rand.Read(raw) // crypto/rand.Read never fails (Go 1.24+).

	return base64.RawURLEncoding.EncodeToString(raw)
}

// render writes page with status, rendered in full first so a failed
// render is a 500, not half a page.
func render(w http.ResponseWriter, r *http.Request, status int, page templ.Component) {
	var body bytes.Buffer

	err := page.Render(r.Context(), &body)
	if err != nil {
		http.Error(w, "could not render the page", http.StatusInternalServerError)

		return
	}

	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	w.WriteHeader(status)
	_, _ = w.Write(body.Bytes())
}
