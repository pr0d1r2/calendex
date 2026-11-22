package calendar

import (
	"calendex/internal/auth"
	"calendex/internal/web"
	"cmp"
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"io"
	"net/http"
	"net/http/cookiejar"
	"net/http/httptest"
	"net/url"
	"os"
	"regexp"
	"strings"
	"testing"
	"time"

	"github.com/a-h/templ"
	"github.com/go-chi/chi/v5"
	"github.com/jackc/pgx/v5"
)

// Paths goconst wants named.
const (
	calendarPath   = "/admin/calendar"
	connectPath    = "/admin/calendar/connect"
	disconnectPath = "/admin/calendar/disconnect"
	callbackPath   = "/oauth/callback"
	loginPath      = "/login"
)

// browser is a cookie-keeping client of the shell with auth and calendar
// mounted, as cmd/calendex wires them.
type browser struct {
	t      *testing.T
	server *httptest.Server
	client *http.Client
	tx     pgx.Tx
	last   string // the body of the last page fetched.
}

// page is the answer to one request.
type page struct {
	code int
	loc  string
}

func newBrowser(t *testing.T, c *Calendar, tx pgx.Tx) *browser {
	t.Helper()

	signIn := auth.New(auth.Config{BaseURL: "http://localhost:3103", SecretKey: "test-secret"}, tx, nil)
	server := httptest.NewServer(web.NewRouter(web.Deps{
		Middleware: []func(http.Handler) http.Handler{signIn.Middleware},
		Routes:     []func(chi.Router){signIn.Routes(nil), c.Routes()},
	}))
	t.Cleanup(server.Close)

	jar, _ := cookiejar.New(nil)

	return &browser{t: t, server: server, tx: tx, client: &http.Client{
		Jar:           jar,
		CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
	}}
}

// owned is a signed-in browser on a calendar talking to g.
func owned(t *testing.T, g *google) (*browser, *Calendar) {
	t.Helper()

	c, tx := newCalendar(t, g)
	b := newBrowser(t, c, tx)
	b.signIn()

	return b, c
}

func (b *browser) do(method, path string, form url.Values) page {
	b.t.Helper()

	req, err := http.NewRequestWithContext(b.t.Context(), method, b.server.URL+path, strings.NewReader(form.Encode()))
	if err != nil {
		b.t.Fatal(err)
	}

	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")

	resp, err := b.client.Do(req)
	if err != nil {
		b.t.Fatal(err)
	}

	body, _ := io.ReadAll(resp.Body)
	_ = resp.Body.Close()
	b.last = string(body)

	return page{code: resp.StatusCode, loc: resp.Header.Get("Location")}
}

func (b *browser) get(path string) page { return b.do(http.MethodGet, path, nil) }

// postForm posts to path with the authenticity_token of the last page,
// as its form would.
func (b *browser) postForm(path string) page {
	b.t.Helper()

	m := regexp.MustCompile(`name="authenticity_token" value="([^"]+)"`).FindStringSubmatch(b.last)
	if m == nil {
		b.t.Fatalf("no authenticity_token on %s", b.last)
	}

	return b.do(http.MethodPost, path, url.Values{auth.CSRFField: {m[1]}})
}

// disconnect posts the disconnect form of the calendar page.
func (b *browser) disconnect() page {
	b.t.Helper()
	b.get(calendarPath)

	return b.postForm(disconnectPath)
}

// signIn makes this browser the owner's through auth's own magic link:
// a fresh token whose digest is in login_tokens, redeemed at /login/:token.
func (b *browser) signIn() {
	b.t.Helper()

	link := rand.Text()
	sum := sha256.Sum256([]byte(link))
	now := time.Now().UTC()

	_, err := b.tx.Exec(b.t.Context(), `INSERT INTO login_tokens (token_sha256, expires_at, created_at, updated_at)
		VALUES ($1, $2, $3, $3)`, hex.EncodeToString(sum[:]), now.Add(time.Minute), now)
	if err != nil {
		b.t.Fatal(err)
	}

	if resp := b.get("/login/" + link); resp.code != http.StatusSeeOther {
		b.t.Fatalf("GET /login/:token = %d; want 303", resp.code)
	}
}

// startConnect follows GET /admin/calendar/connect and answers the state
// it sent to Google.
func (b *browser) startConnect(query string) url.Values {
	b.t.Helper()

	resp := b.get(connectPath + query)
	if resp.code != http.StatusFound {
		b.t.Fatalf("GET connect = %d; want 302", resp.code)
	}

	target, _ := url.Parse(resp.loc)

	return target.Query()
}

// callback is GET /oauth/callback with the fake code and that state.
func (b *browser) callback(state string) page {
	return b.get(callbackPath + "?" + url.Values{fieldCode: {fakeCode}, "state": {state}}.Encode())
}

func connectedNow(t *testing.T, c *Calendar) bool {
	t.Helper()

	connected, err := c.Connected(t.Context())
	if err != nil {
		t.Fatal(err)
	}

	return connected
}

// .:V11: every calendar page, the callback included, needs the owner.
func TestWithoutTheOwnerSessionEveryPageGoes303ToLogin(t *testing.T) {
	t.Parallel()

	c, tx := newCalendar(t, newGoogle(t))
	b := newBrowser(t, c, tx)

	for _, path := range []string{calendarPath, connectPath, callbackPath + "?code=fake-code&state=st"} {
		if resp := b.get(path); resp.code != http.StatusSeeOther || resp.loc != loginPath {
			t.Errorf("GET %s = %d → %q; want 303 /login", path, resp.code, resp.loc)
		}
	}

	if connectedNow(t, c) {
		t.Fatal("the callback stored a credential without the owner session")
	}
}

func TestTheCalendarPageShowsTheConnectLinkWhileDisconnected(t *testing.T) {
	t.Parallel()

	b, _ := owned(t, newGoogle(t))

	resp := b.get(calendarPath)
	if resp.code != http.StatusOK || !strings.Contains(b.last, `id="calendar-status" data-connected="false"`) ||
		!strings.Contains(b.last, `id="calendar-connect" href="/admin/calendar/connect"`) ||
		!strings.Contains(b.last, `id="logout-form"`) || strings.Contains(b.last, "calendar-disconnect-form") {
		t.Fatalf("GET /admin/calendar = %d %s; want the connect link", resp.code, b.last)
	}
}

func TestTheCalendarPageShowsTheDisconnectFormWhileConnected(t *testing.T) {
	t.Parallel()

	b, c := owned(t, newGoogle(t))
	connect(t, c)

	b.get(calendarPath)

	if !strings.Contains(b.last, `id="calendar-status" data-connected="true"`) ||
		!strings.Contains(b.last, `id="calendar-disconnect-form"`) || strings.Contains(b.last, "calendar-connect") {
		t.Fatalf("GET /admin/calendar = %s; want the disconnect form", b.last)
	}
}

func TestTheCalendarPageIs500WhenTheDatabaseFails(t *testing.T) {
	t.Parallel()

	c, tx := newCalendar(t, newGoogle(t))
	c.db = failingDB{}
	b := newBrowser(t, c, tx)
	b.signIn()

	if resp := b.get(calendarPath); resp.code != http.StatusInternalServerError {
		t.Fatalf("GET /admin/calendar = %d; want 500", resp.code)
	}
}

func TestConnectRedirects302ToTheAuthorizeEndpointWithA256BitState(t *testing.T) {
	t.Parallel()

	g := newGoogle(t)
	b, _ := owned(t, g)

	resp := b.get(connectPath)
	if resp.code != http.StatusFound || !strings.HasPrefix(resp.loc, g.server.URL+"/o/oauth2/v2/auth?") {
		t.Fatalf("GET connect = %d → %s; want 302 to the authorize endpoint", resp.code, resp.loc)
	}

	target, _ := url.Parse(resp.loc)
	query := target.Query()

	if !regexp.MustCompile(`\A[\w-]{43}\z`).MatchString(query.Get("state")) || query.Has("login_hint") ||
		query.Get("response_type") != fieldCode {
		t.Fatalf("authorize query = %v; want a 43-character state and no login hint", query)
	}
}

func TestConnectAsksANewStateEachTimeAndOnlyTheLastCounts(t *testing.T) {
	t.Parallel()

	b, c := owned(t, newGoogle(t))
	first := b.startConnect("").Get("state")
	second := b.startConnect("").Get("state")

	if first == second {
		t.Fatal("connect gave the same state twice")
	}

	if resp := b.callback(first); resp.code != http.StatusBadRequest || connectedNow(t, c) {
		t.Fatalf("callback with the earlier state = %d; want 400, nothing stored", resp.code)
	}
}

func TestConnectPassesTheLoginHintOn(t *testing.T) {
	t.Parallel()

	b, _ := owned(t, newGoogle(t))

	if hint := b.startConnect("?login_hint=" + expiredHint).Get("login_hint"); hint != expiredHint {
		t.Fatalf("login_hint = %q; want expired", hint)
	}
}

func TestTheCallbackStoresTheTokensAndGoes303ToTheCalendar(t *testing.T) {
	t.Parallel()

	g := newGoogle(t)
	b, c := owned(t, g)

	resp := b.callback(b.startConnect("").Get("state"))
	if resp.code != http.StatusSeeOther || resp.loc != calendarPath {
		t.Fatalf("callback = %d → %q; want 303 /admin/calendar", resp.code, resp.loc)
	}

	cred, err := c.current(t.Context())
	if err != nil || cred.refreshToken != fakeRefresh || formOf(t, g.taken(tokenRoute)[0]).Get(fieldCode) != fakeCode {
		t.Fatalf("stored %+v, %v; want token.json's refresh token for fake-code", cred, err)
	}

	b.get(calendarPath)

	if !strings.Contains(b.last, `<p id="calendar-notice">Google Calendar connected.</p>`) {
		t.Fatalf("calendar page after connecting = %s; want the notice", b.last)
	}
}

func TestTheCallbackUsesTheStateUp(t *testing.T) {
	t.Parallel()

	b, _ := owned(t, newGoogle(t))
	state := b.startConnect("").Get("state")
	b.callback(state)

	if resp := b.callback(state); resp.code != http.StatusBadRequest {
		t.Fatalf("second callback with the same state = %d; want 400", resp.code)
	}
}

// calendar:V1: another state is 400, the code is never exchanged.
func TestTheCallbackRefusesAnotherStateWith400AndExchangesNothing(t *testing.T) {
	t.Parallel()

	g := newGoogle(t)
	b, c := owned(t, g)
	b.startConnect("")

	resp := b.callback("st-2")
	if resp.code != http.StatusBadRequest || connectedNow(t, c) || len(g.taken(tokenRoute)) != 0 {
		t.Fatalf("callback with another state = %d, %d exchanges; want 400, none", resp.code,
			len(g.taken(tokenRoute)))
	}

	if !strings.Contains(b.last, "did not start from this session") || !strings.Contains(b.last, `id="calendar-alert"`) ||
		!strings.Contains(b.last, `data-connected="false"`) {
		t.Fatalf("400 page = %s; want the calendar page with the alert", b.last)
	}
}

func TestTheCallbackRefusesAStateThisSessionNeverIssued(t *testing.T) {
	t.Parallel()

	b, c := owned(t, newGoogle(t))

	for _, state := range []string{"", "st-1"} {
		if resp := b.callback(state); resp.code != http.StatusBadRequest || connectedNow(t, c) {
			t.Errorf("callback with state %q and none issued = %d; want 400", state, resp.code)
		}
	}
}

func TestTheCallbackRefusesAMissingState(t *testing.T) {
	t.Parallel()

	b, _ := owned(t, newGoogle(t))
	b.startConnect("")

	if resp := b.get(callbackPath + "?code=fake-code"); resp.code != http.StatusBadRequest {
		t.Fatalf("callback without a state = %d; want 400", resp.code)
	}
}

func TestARefusedExchangeStoresNothingAndSaysSo(t *testing.T) {
	t.Parallel()

	g := newGoogle(t)
	g.set(tokenRoute, http.StatusBadRequest, []byte(`{"error":"invalid_grant"}`))

	b, c := owned(t, g)

	resp := b.callback(b.startConnect("").Get("state"))
	if resp.code != http.StatusSeeOther || resp.loc != calendarPath || connectedNow(t, c) {
		t.Fatalf("refused exchange = %d → %q; want 303 /admin/calendar, nothing stored", resp.code, resp.loc)
	}

	b.get(calendarPath)

	if !strings.Contains(b.last, `<p id="calendar-alert">Google did not connect the calendar. Try again.</p>`) {
		t.Fatalf("calendar page = %s; want the failed alert", b.last)
	}
}

func TestATokenResponseWithoutARefreshTokenStoresNothing(t *testing.T) {
	t.Parallel()

	g := newGoogle(t)
	g.set(tokenRoute, http.StatusOK, []byte(`{"access_token":"a","expires_in":3599}`))

	b, c := owned(t, g)

	if resp := b.callback(b.startConnect("").Get("state")); resp.code != http.StatusSeeOther ||
		connectedNow(t, c) {
		t.Fatalf("callback = %d; want 303, nothing stored", resp.code)
	}
}

func TestTheCallbackIs500WhenTheCredentialCannotBeStored(t *testing.T) {
	t.Parallel()

	c, tx := newCalendar(t, newGoogle(t))
	c.db = failingDB{}
	b := newBrowser(t, c, tx)
	b.signIn()

	if resp := b.callback(b.startConnect("").Get("state")); resp.code != http.StatusInternalServerError {
		t.Fatalf("callback = %d; want 500", resp.code)
	}
}

func TestDisconnectRevokesTheRefreshTokenAndForgetsTheTokens(t *testing.T) {
	t.Parallel()

	g := newGoogle(t)
	b, c := owned(t, g)
	connect(t, c)

	resp := b.disconnect()
	if resp.code != http.StatusSeeOther || resp.loc != calendarPath || connectedNow(t, c) {
		t.Fatalf("disconnect = %d → %q; want 303 /admin/calendar, nothing kept", resp.code, resp.loc)
	}

	if revokes := g.taken(revokeRoute); len(revokes) != 1 || formOf(t, revokes[0]).Get("token") != storedRefresh {
		t.Fatalf("revokes = %+v; want the refresh token's", revokes)
	}

	b.get(calendarPath)

	if !strings.Contains(b.last, `<p id="calendar-notice">Google Calendar disconnected.</p>`) {
		t.Fatalf("calendar page = %s; want the disconnected notice", b.last)
	}
}

func TestDisconnectForgetsTheTokensEvenWhenGoogleCannotRevoke(t *testing.T) {
	t.Parallel()

	g := newGoogle(t)
	g.set(revokeRoute, http.StatusInternalServerError, fixture(t, "error-500"))

	b, c := owned(t, g)
	connect(t, c)

	if resp := b.disconnect(); resp.code != http.StatusSeeOther || connectedNow(t, c) {
		t.Fatalf("disconnect = %d; want 303 and the tokens gone", resp.code)
	}
}

func TestDisconnectForgetsACredentialItCannotRead(t *testing.T) {
	t.Parallel()

	g := newGoogle(t)
	b, c := owned(t, g)
	connect(t, c)
	c.sealer = newSealer("another-secret")

	if resp := b.disconnect(); resp.code != http.StatusSeeOther || connectedNow(t, c) || len(g.taken(revokeRoute)) != 0 {
		t.Fatalf("disconnect = %d; want 303, the row gone, no revoke", resp.code)
	}
}

func TestDisconnectWhileDisconnectedAsksGoogleNothing(t *testing.T) {
	t.Parallel()

	g := newGoogle(t)
	b, _ := owned(t, g)

	if resp := b.disconnect(); resp.code != http.StatusSeeOther || len(g.all()) != 0 {
		t.Fatalf("disconnect = %d after %d requests; want 303, none", resp.code, len(g.all()))
	}
}

// .:V11: the form is CSRF-checked, and the owner session is needed.
func TestDisconnectWithoutTheTokenOrTheOwnerKeepsTheTokens(t *testing.T) {
	t.Parallel()

	b, c := owned(t, newGoogle(t))
	connect(t, c)

	if resp := b.do(http.MethodPost, disconnectPath, url.Values{}); resp.code != http.StatusForbidden ||
		!connectedNow(t, c) {
		t.Fatalf("disconnect without a token = %d; want 403, tokens kept", resp.code)
	}

	stranger := newBrowser(t, c, b.tx)
	stranger.get(loginPath)

	resp := stranger.postForm(disconnectPath)
	if resp.code != http.StatusSeeOther || resp.loc != loginPath || !connectedNow(t, c) {
		t.Fatalf("disconnect without the owner = %d → %q; want 303 /login, tokens kept", resp.code, resp.loc)
	}
}

func TestDisconnectIs500WhenTheCredentialCannotBeDeleted(t *testing.T) {
	t.Parallel()

	c, tx := newCalendar(t, newGoogle(t))
	b := newBrowser(t, c, tx)
	b.signIn()
	b.get(calendarPath)

	c.db = failingDB{}

	if resp := b.postForm(disconnectPath); resp.code != http.StatusInternalServerError {
		t.Fatalf("disconnect = %d; want 500", resp.code)
	}
}

func TestRenderIs500WhenThePageFails(t *testing.T) {
	t.Parallel()

	failing := templ.ComponentFunc(func(context.Context, io.Writer) error { return errBoom })
	w := httptest.NewRecorder()
	render(w, httptest.NewRequestWithContext(t.Context(), http.MethodGet, calendarPath, nil), http.StatusOK, failing)

	if w.Code != http.StatusInternalServerError {
		t.Fatalf("render(failing) = %d; want 500", w.Code)
	}
}

func TestNewStateIs256BitsURLSafe(t *testing.T) {
	t.Parallel()

	if state := newState(); !regexp.MustCompile(`\A[\w-]{43}\z`).MatchString(state) || state == newState() {
		t.Fatalf("newState() = %q; want 43 URL-safe characters, new each time", state)
	}
}

// Rails calendar B1: the whole connect, through the real fake Google's
// authorize redirect and token endpoint, with the expired login hint, then
// a busy call that must refresh.
func TestSmokeConnectThroughTheRealFakeGoogle(t *testing.T) {
	t.Parallel()

	base := cmp.Or(os.Getenv("GOOGLE_OAUTH_BASE"), DefaultGoogleBase)
	tx := txDB(t)
	c := New(testConfig(base), tx)
	b := newBrowser(t, c, tx)
	b.signIn()

	authorize := b.get(connectPath + "?login_hint=expired").loc

	req, _ := http.NewRequestWithContext(t.Context(), http.MethodGet, authorize, nil)

	resp, err := b.client.Do(req)
	if err != nil {
		t.Fatalf("GET %s: %v; is the fake Google up?", authorize, err)
	}

	_ = resp.Body.Close()
	back, _ := url.Parse(resp.Header.Get("Location"))

	if done := b.get(back.RequestURI()); done.code != http.StatusSeeOther || done.loc != calendarPath {
		t.Fatalf("callback %s = %d → %q; want 303 /admin/calendar", back, done.code, done.loc)
	}

	from, to := week()
	busy, err := c.Busy(t.Context(), from, to)

	if errors.Is(err, ErrGoogle) || len(busy) == 0 {
		t.Fatalf("busy after an expired connect = %v, %v; want a refresh and the busy list", busy, err)
	}
}
