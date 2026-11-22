package calendar

import (
	"calendex/internal/auth"
	"calendex/internal/web"
	"crypto/rand"
	"crypto/subtle"
	"encoding/base64"
	"errors"
	"net/http"

	"github.com/a-h/templ"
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

// Routes is GET /admin/calendar, GET /admin/calendar/connect, POST
// /admin/calendar/disconnect and GET /oauth/callback (root §I, calendar
// §I). auth's Gate guards the /admin paths and checks CSRF; the callback
// sits behind the owner session too, since the state it checks lives
// there (.:V11, calendar:V4).
func (c *Calendar) Routes() web.Table {
	return web.Table{Routes: []web.Route{
		{Method: http.MethodGet, Path: "/admin/calendar", Handle: c.show},
		{Method: http.MethodGet, Path: "/admin/calendar/connect", Handle: c.connect},
		{Method: http.MethodPost, Path: "/admin/calendar/disconnect", Handle: c.disconnect},
		{Method: http.MethodGet, Path: "/oauth/callback", Handle: auth.OwnerOnly(c.callback)},
	}}
}

// show is GET /admin/calendar: connected or not, and the button for the
// other.
func (c *Calendar) show(req web.Request) web.Reply {
	ctx := req.Context()

	return c.page(req, http.StatusOK, auth.Flash(ctx, noticeKind), auth.Flash(ctx, alertKind))
}

// connect is GET /admin/calendar/connect: 302 to Google's consent with a
// fresh random state bound to this session. A login_hint is passed on.
func (c *Calendar) connect(req web.Request) web.Reply {
	state := newState()
	auth.SetValue(req.Context(), StateKey, state)

	return web.Redirect(http.StatusFound, c.authorizeURL(state, req.Query("login_hint")))
}

// callback is GET /oauth/callback?code&state: a matching state stores the
// tokens of the code and answers 303 /admin/calendar; a missing or other
// state is 400 with the page, and the code is never exchanged
// (calendar:V1). A refused exchange stores nothing and says so.
func (c *Calendar) callback(req web.Request) web.Reply {
	ctx := req.Context()

	if !stateMatches(req, req.Query("state")) {
		return c.page(req, http.StatusBadRequest, "", stateAlert)
	}

	tok, err := c.exchange(ctx, req.Query(fieldCode))
	if err == nil {
		err = c.store(ctx, tok)
	}

	switch {
	case err == nil:
		auth.SetFlash(ctx, noticeKind, connectedNotice)
	case errors.Is(err, ErrGoogle):
		auth.SetFlash(ctx, alertKind, failedAlert)
	default:
		return web.Error(http.StatusInternalServerError, "could not store the calendar credential")
	}

	return web.Redirect(http.StatusSeeOther, "/admin/calendar")
}

// disconnect is POST /admin/calendar/disconnect (CSRF-checked by auth's
// Gate): revokes the refresh token at Google when it can and forgets the
// tokens whatever Google answers, 303 /admin/calendar.
func (c *Calendar) disconnect(req web.Request) web.Reply {
	ctx := req.Context()

	// Best effort: a credential that cannot be read, or a Google failure,
	// must not keep the owner connected.
	if cred, _ := c.current(ctx); cred != nil {
		_ = c.revoke(ctx, cred.refreshToken)
	}

	err := c.forget(ctx)
	if err != nil {
		return web.Error(http.StatusInternalServerError, "could not delete the calendar credential")
	}

	auth.SetFlash(ctx, noticeKind, disconnectedNotice)

	return web.Redirect(http.StatusSeeOther, "/admin/calendar")
}

// page is the calendar page with status and this render's flashes.
func (c *Calendar) page(req web.Request, status int, notice, alert string) web.Reply {
	connected, err := c.Connected(req.Context())
	if err != nil {
		return web.Error(http.StatusInternalServerError, "could not read the calendar credential")
	}

	return render(status, Page(connected, notice, alert))
}

// render is page with status, rendered in full first so a failed render
// is a 500, not half a page.
func render(status int, page templ.Component) web.Reply {
	return web.Page(status, page, "could not render the page")
}

// stateMatches reports whether sent equals the state this session issued,
// compared in constant time; the issued one is used up either way.
func stateMatches(req web.Request, sent string) bool {
	issued := auth.Value(req.Context(), StateKey)
	auth.SetValue(req.Context(), StateKey, "")

	return issued != "" && subtle.ConstantTimeCompare([]byte(issued), []byte(sent)) == 1
}

// newState is a URL-safe, unpadded base64 state of stateBytes random bytes.
func newState() string {
	raw := make([]byte, stateBytes)
	_, _ = rand.Read(raw) // crypto/rand.Read never fails (Go 1.24+).

	return base64.RawURLEncoding.EncodeToString(raw)
}
