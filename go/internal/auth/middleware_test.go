package auth

import (
	"calendex/internal/web"
	"io"
	"maps"
	"net/http"
	"net/http/cookiejar"
	"net/http/httptest"
	"net/url"
	"regexp"
	"strings"
	"testing"
)

// reply is what a test reads of a response; the body is in browser.last.
type reply struct {
	code    int
	loc     string
	ctype   string
	cookies []*http.Cookie
}

// browser is a client with a cookie jar that does not follow redirects,
// against the shell router with auth mounted, plus probe routes.
type browser struct {
	t      *testing.T
	server *httptest.Server
	client *http.Client
	last   string // the body of the last page fetched.
}

// reached is what a probe route answers once the request got through.
const reached = "reached"

// adminThing is a probe page under /admin.
const adminThing = "/admin/thing"

// probes are routes standing in for other nodes' pages behind the gate.
func probes() web.Table {
	ok := func(web.Request) web.Reply { return web.Text(http.StatusOK, reached) }

	return web.Table{Routes: []web.Route{
		{Method: http.MethodGet, Path: adminPath, Handle: ok},
		{Method: http.MethodPost, Path: adminThing, Handle: ok},
		{Method: http.MethodGet, Path: adminThing, Handle: ok},
		{Method: http.MethodGet, Path: "/administrator", Handle: ok},
		{Method: http.MethodPost, Path: "/public", Handle: ok},
	}}
}

// silent answers GET /silent by writing nothing at all, inside the gate.
func silent(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/silent" {
			next.ServeHTTP(w, r)
		}
	})
}

func newBrowser(t *testing.T, a *Auth, jobs Jobs) *browser {
	t.Helper()

	server := httptest.NewServer(web.NewRouter(web.Deps{
		Middleware: []func(http.Handler) http.Handler{a.Middleware, silent},
		Tables:     []web.Table{a.Routes(jobs), probes()},
	}))
	t.Cleanup(server.Close)

	jar, _ := cookiejar.New(nil)

	return &browser{t: t, server: server, client: &http.Client{
		Jar:           jar,
		CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
	}}
}

func (b *browser) do(method, path string, form url.Values, header http.Header) reply {
	b.t.Helper()

	req, err := http.NewRequestWithContext(b.t.Context(), method, b.server.URL+path, strings.NewReader(form.Encode()))
	if err != nil {
		b.t.Fatal(err)
	}

	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")

	maps.Copy(req.Header, header)

	resp, err := b.client.Do(req)
	if err != nil {
		b.t.Fatal(err)
	}

	body, _ := io.ReadAll(resp.Body)
	_ = resp.Body.Close()
	b.last = string(body)

	return reply{
		code: resp.StatusCode, loc: resp.Header.Get("Location"), ctype: resp.Header.Get("Content-Type"),
		cookies: resp.Cookies(),
	}
}

func (b *browser) get(path string) reply { return b.do(http.MethodGet, path, nil, nil) }

// post sends form with the hidden authenticity_token of the last page.
func (b *browser) post(path string, form url.Values) reply {
	b.t.Helper()

	if form == nil {
		form = url.Values{}
	}

	form.Set(CSRFField, b.formToken())

	return b.do(http.MethodPost, path, form, nil)
}

func (b *browser) formToken() string {
	m := regexp.MustCompile(`name="authenticity_token" value="([^"]+)"`).FindStringSubmatch(b.last)
	if m == nil {
		b.t.Fatalf("no authenticity_token field in %s", b.last)
	}

	return m[1]
}

func (b *browser) metaToken() string {
	m := regexp.MustCompile(`<meta name="csrf-token" content="([^"]+)"`).FindStringSubmatch(b.last)
	if m == nil {
		b.t.Fatalf("no csrf-token meta in %s", b.last)
	}

	return m[1]
}

// signIn makes this browser the owner's, as a redeemed link does.
func (b *browser) signIn(t *testing.T, a *Auth) {
	t.Helper()

	if resp := b.get("/login/" + issued(t, a)); resp.code != http.StatusSeeOther {
		t.Fatalf("GET /login/:token = %d; want 303", resp.code)
	}
}

// auth:V2, .:V11: /admin and /admin/* without the owner's session.
func TestAdminPagesWithoutASessionGo303ToLogin(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())
	b := newBrowser(t, a, &fakeJobs{})

	for _, path := range []string{adminPath, adminThing, "/admin/no-such-page"} {
		resp := b.get(path)
		if resp.code != http.StatusSeeOther || resp.loc != loginPath || b.last == reached {
			t.Errorf("GET %s = %d → %q; want 303 /login before the page runs", path, resp.code, resp.loc)
		}
	}
}

func TestAdminStateChangeWithoutASessionRunsNothing(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())
	b := newBrowser(t, a, &fakeJobs{})
	b.get(loginPath)

	resp := b.post(adminThing, nil)
	if resp.code != http.StatusSeeOther || resp.loc != loginPath || b.last == reached {
		t.Fatalf("POST /admin/thing = %d → %q; want 303 /login", resp.code, resp.loc)
	}
}

func TestAdminPagesServeTheOwner(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())
	b := newBrowser(t, a, &fakeJobs{})
	b.signIn(t, a)

	for _, path := range []string{adminPath, adminThing} {
		if resp := b.get(path); resp.code != http.StatusOK || b.last != reached {
			t.Errorf("GET %s as the owner = %d %q; want 200", path, resp.code, b.last)
		}
	}
}

func TestAPathOnlyStartingWithAdminIsNotGuarded(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())

	if resp := newBrowser(t, a, &fakeJobs{}).get("/administrator"); resp.code != http.StatusOK {
		t.Fatalf("GET /administrator = %d; want 200, it is not under /admin", resp.code)
	}
}

func TestASessionThatIsNotTheOwnersIsRefused(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())
	b := newBrowser(t, a, &fakeJobs{})
	other := codec{key: Config{SecretKey: "another-secret"}.signingKey()}
	forged := other.encode(&session{Owner: true, CSRF: "c"})
	u, _ := url.Parse(b.server.URL)
	//nolint:gosec // a test cookie for a plain-http test server, attributes beside the point.
	b.client.Jar.SetCookies(u, []*http.Cookie{{Name: CookieName, Value: forged}})

	if resp := b.get(adminPath); resp.code != http.StatusSeeOther {
		t.Fatalf("GET /admin with a cookie another key signed = %d; want 303", resp.code)
	}
}

func TestOwnerOnlyGuardsAnyRoute(t *testing.T) {
	t.Parallel()

	reached := web.Serve(OwnerOnly(func(web.Request) web.Reply { return web.Text(http.StatusTeapot, "") }))

	rec := httptest.NewRecorder()
	reached.ServeHTTP(rec, httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/oauth", nil))

	if rec.Code != http.StatusSeeOther || rec.Header().Get("Location") != loginPath {
		t.Fatalf("OwnerOnly without a session = %d → %q; want 303 /login", rec.Code, rec.Header().Get("Location"))
	}

	rec = httptest.NewRecorder()
	owned := withSession(t.Context(), &session{Owner: true})
	reached.ServeHTTP(rec, httptest.NewRequestWithContext(owned, http.MethodGet, "/oauth", nil))

	if rec.Code != http.StatusTeapot {
		t.Fatalf("OwnerOnly for the owner = %d; want the route's 418", rec.Code)
	}
}

// .:V11: every state change carries the session's token.
func TestAPostWithoutTheTokenIs403(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())
	b := newBrowser(t, a, &fakeJobs{})
	b.get(loginPath)

	for name, form := range map[string]url.Values{
		"no token":    {},
		"wrong token": {CSRFField: {"wrong"}},
	} {
		if resp := b.do(http.MethodPost, "/public", form, nil); resp.code != http.StatusForbidden {
			t.Errorf("POST /public with %s = %d; want 403", name, resp.code)
		}
	}
}

func TestAPostWithoutAnyCookieIs403(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())

	resp := newBrowser(t, a, &fakeJobs{}).do(http.MethodPost, "/public", url.Values{CSRFField: {""}}, nil)
	if resp.code != http.StatusForbidden {
		t.Fatalf("POST /public with no session = %d; want 403", resp.code)
	}
}

func TestAPostWithTheFormTokenPasses(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())
	b := newBrowser(t, a, &fakeJobs{})
	b.get(loginPath)

	if resp := b.post("/public", nil); resp.code != http.StatusOK || b.last != reached {
		t.Fatalf("POST /public with the form token = %d; want 200", resp.code)
	}
}

func TestAPostWithTheMetaTokenAsHeaderPasses(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())
	b := newBrowser(t, a, &fakeJobs{})
	b.get(loginPath)

	resp := b.do(http.MethodPost, "/public", nil, http.Header{CSRFHeader: {b.metaToken()}})
	if resp.code != http.StatusOK {
		t.Fatalf("POST /public with X-CSRF-Token = %d; want 200", resp.code)
	}
}

func TestACrossSiteBrowserPostIs403EvenWithTheToken(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())
	b := newBrowser(t, a, &fakeJobs{})
	b.get(loginPath)

	form := url.Values{CSRFField: {b.formToken()}}
	if resp := b.do(http.MethodPost, "/public", form, http.Header{"Sec-Fetch-Site": {"cross-site"}}); resp.code !=
		http.StatusForbidden {
		t.Fatalf("cross-site POST /public = %d; want 403", resp.code)
	}
}

func TestAGetSetsTheSessionCookieEvenWithAnEmptyBody(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())

	resp := newBrowser(t, a, &fakeJobs{}).get("/silent")
	if resp.code != http.StatusOK || len(resp.cookies) != 1 || resp.cookies[0].Name != CookieName {
		t.Fatalf("GET /silent = %d, cookies %v; want 200 and the new session's cookie", resp.code, resp.cookies)
	}
}

func TestAnUnchangedSessionIsNotWrittenAgain(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())
	b := newBrowser(t, a, &fakeJobs{})
	b.get("/silent")

	if resp := b.get("/silent"); len(resp.cookies) != 0 {
		t.Fatalf("second GET /silent set %v; want no cookie", resp.cookies)
	}
}
