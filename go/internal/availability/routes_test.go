package availability

import (
	"calendex/internal/auth"
	authqueries "calendex/internal/auth/queries"
	"calendex/internal/availability/queries"
	"calendex/internal/web"
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"io"
	"net/http"
	"net/http/cookiejar"
	"net/http/httptest"
	"net/url"
	"regexp"
	"strings"
	"testing"
	"time"

	"github.com/a-h/templ"
	"github.com/go-chi/chi/v5"
)

// csrfMeta finds the layout's CSRF token.
var csrfMeta = regexp.MustCompile(`<meta name="csrf-token" content="([^"]+)">`)

// reply is what a test reads of a response.
type reply struct {
	code int
	loc  string
	body string
}

// browser drives the shell router with auth and this node mounted, as a
// browser would: a cookie jar, no redirects followed, the page's CSRF
// token sent back with every POST.
type browser struct {
	t      *testing.T
	server *httptest.Server
	client *http.Client
	csrf   string
}

func newBrowser(t *testing.T, a *Availability, db authqueries.DBTX) *browser {
	t.Helper()

	signIn := auth.New(auth.Config{SecretKey: "availability-test"}, db, nil)
	server := httptest.NewServer(web.NewRouter(web.Deps{
		Middleware: []func(http.Handler) http.Handler{signIn.Middleware},
		Routes:     []func(chi.Router){signIn.Routes(nil), a.Routes()},
	}))
	t.Cleanup(server.Close)

	jar, _ := cookiejar.New(nil)

	return &browser{t: t, server: server, client: &http.Client{
		Jar:           jar,
		CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
	}}
}

// owner is a browser signed in as the owner through a real magic link
// (auth's own redeem), holding the session's CSRF token.
func owner(t *testing.T, a *Availability, db authqueries.DBTX) *browser {
	t.Helper()

	token := rand.Text() // one per browser: a test may sign in more than once.
	sum := sha256.Sum256([]byte(token))

	err := authqueries.New(db).IssueLoginToken(t.Context(), authqueries.IssueLoginTokenParams{
		TokenSha256: hex.EncodeToString(sum[:]),
		ExpiresAt:   time.Now().UTC().Add(time.Hour),
		Now:         time.Now().UTC(),
	})
	if err != nil {
		t.Fatal(err)
	}

	b := newBrowser(t, a, db)
	if resp := b.get("/login/" + token); resp.code != http.StatusSeeOther || resp.loc != "/admin" {
		t.Fatalf("sign in = %d → %q; want 303 /admin", resp.code, resp.loc)
	}

	b.get("/login")

	return b
}

func (b *browser) do(method, path string, form url.Values) reply {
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

	defer func() { _ = resp.Body.Close() }()

	body, _ := io.ReadAll(resp.Body)
	if match := csrfMeta.FindSubmatch(body); match != nil {
		b.csrf = string(match[1])
	}

	return reply{code: resp.StatusCode, loc: resp.Header.Get("Location"), body: string(body)}
}

func (b *browser) get(path string) reply {
	b.t.Helper()

	return b.do(http.MethodGet, path, nil)
}

// post sends form with the session's CSRF token, as the page's form does.
func (b *browser) post(path string, form url.Values) reply {
	b.t.Helper()

	if form == nil {
		form = url.Values{}
	}

	form.Set(auth.CSRFField, b.csrf)

	return b.do(http.MethodPost, path, form)
}

// fields is scope[name]=value for each pair, as a form sends them.
func fields(scope string, pairs ...string) url.Values {
	form := url.Values{}
	for i := 0; i+1 < len(pairs); i += 2 {
		form.Add(scope+"["+pairs[i]+"]", pairs[i+1])
	}

	return form
}

// withMethod is form with `_method` set, as a Rails-style form sends it.
func withMethod(form url.Values, method string) url.Values {
	form.Set(methodField, method)

	return form
}

// spent is how many queries do sent.
func spent(counter interface{ Count() int64 }, do func()) int64 {
	before := counter.Count()

	do()

	return counter.Count() - before
}

// .:V11: every page is behind the owner session; auth's guard sends a
// browser without one to /login, and nothing is stored.
func TestEveryPageSendsAStrangerToLogin(t *testing.T) {
	t.Parallel()

	db, _ := txDB(t)
	b := newBrowser(t, newNode(t, db, lateNovember()), db)

	for _, path := range []string{eventTypesPath, eventTypesPath + "/new", rulesPath, overridesPath} {
		if resp := b.get(path); resp.code != http.StatusSeeOther || resp.loc != "/login" {
			t.Errorf("GET %s = %d → %q; want 303 /login", path, resp.code, resp.loc)
		}
	}

	b.get("/login")

	for path, form := range map[string]url.Values{
		eventTypesPath: fields(eventTypeScope, nameField, "x", "slug", "stranger", durationField, "30"),
		rulesPath:      fields(ruleScope, "weekday", "1", "start_time", at0900, "end_time", "17:00"),
		overridesPath:  fields(overrideScope, "date", christmasEve, "start_time", at0900, "end_time", "17:00"),
	} {
		if resp := b.post(path, form); resp.code != http.StatusSeeOther || resp.loc != "/login" {
			t.Errorf("POST %s = %d → %q; want 303 /login", path, resp.code, resp.loc)
		}
	}

	if rows, _ := queries.New(db).ListEventTypes(t.Context()); len(rows) != 0 {
		t.Fatalf("a stranger stored %v", rows)
	}
}

// .:V11: a state change without the session's token is refused (auth's
// 403) and changes nothing.
func TestAPostWithoutTheCSRFTokenIsRefused(t *testing.T) {
	t.Parallel()

	db, _ := txDB(t)
	a := newNode(t, db, lateNovember())
	id := rule(t, db, 1, at0900, "17:00")
	b := owner(t, a, db)

	resp := b.do(http.MethodPost, rowPath(rulesPath, id), withMethod(url.Values{}, deleteMethod))
	if rows, _ := queries.New(db).ListRules(t.Context()); resp.code != http.StatusForbidden || len(rows) != 1 {
		t.Fatalf("DELETE without a token = %d, %d rules left; want 403 and the rule kept", resp.code, len(rows))
	}
}

func TestMethodOverrideTurnsAPostIntoTheMethodItNames(t *testing.T) {
	t.Parallel()

	seen := func(form url.Values, method string) string {
		var got string

		router := chi.NewRouter()
		router.Route("/x", func(r chi.Router) {
			r.Use(methodOverride)
			r.MethodFunc(http.MethodPost, "/", func(_ http.ResponseWriter, r *http.Request) { got = r.Method })
			r.Patch("/", func(_ http.ResponseWriter, r *http.Request) { got = r.Method })
			r.Put("/", func(_ http.ResponseWriter, r *http.Request) { got = r.Method })
			r.Delete("/", func(_ http.ResponseWriter, r *http.Request) { got = r.Method })
			r.Get("/", func(_ http.ResponseWriter, r *http.Request) { got = r.Method })
		})

		req := httptest.NewRequestWithContext(t.Context(), method, "/x/", strings.NewReader(form.Encode()))
		req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
		router.ServeHTTP(httptest.NewRecorder(), req)

		return got
	}

	for _, c := range []struct{ method, field, want string }{
		{http.MethodPost, deleteMethod, http.MethodDelete},
		{http.MethodPost, "PATCH", http.MethodPatch},
		{http.MethodPost, "put", http.MethodPut},
		{http.MethodPost, "get", http.MethodPost},
		{http.MethodPost, "", http.MethodPost},
		{http.MethodGet, deleteMethod, http.MethodGet},
	} {
		if got := seen(url.Values{methodField: {c.field}}, c.method); got != c.want {
			t.Errorf("%s with _method=%q reached %s; want %s", c.method, c.field, got, c.want)
		}
	}
}

func TestMethodOverrideWorksWithoutAChiRouter(t *testing.T) {
	t.Parallel()

	var got string

	handler := methodOverride(http.HandlerFunc(func(_ http.ResponseWriter, r *http.Request) { got = r.Method }))
	req := httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/", strings.NewReader("_method=delete"))
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	handler.ServeHTTP(httptest.NewRecorder(), req)

	if got != http.MethodDelete {
		t.Fatalf("methodOverride outside chi reached %s; want DELETE", got)
	}
}

// Rails find: an id that is no row's is 404, whatever its shape.
func TestAnUnknownIDIsNotFound(t *testing.T) {
	t.Parallel()

	db, _ := txDB(t)
	a := newNode(t, db, lateNovember())
	b := owner(t, a, db)

	for _, c := range []struct{ method, path string }{
		{http.MethodGet, eventTypesPath + "/0/edit"},
		{http.MethodGet, eventTypesPath + "/abc/edit"},
		{http.MethodPatch, eventTypesPath + "/999999999"},
		{http.MethodDelete, eventTypesPath + "/999999999"},
		{http.MethodDelete, eventTypesPath + "/x"},
		{http.MethodDelete, rulesPath + "/999999999"},
		{http.MethodDelete, overridesPath + "/-1"},
	} {
		var resp reply
		if c.method == http.MethodGet {
			resp = b.get(c.path)
		} else {
			resp = b.post(c.path, withMethod(fields(eventTypeScope, nameField, "x"), c.method))
		}

		if resp.code != http.StatusNotFound {
			t.Errorf("%s %s = %d; want 404", c.method, c.path, resp.code)
		}
	}
}

func TestRenderAnswers500WhenThePageFails(t *testing.T) {
	t.Parallel()

	rec := httptest.NewRecorder()
	render(rec, httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/", nil), http.StatusOK,
		templ.ComponentFunc(func(context.Context, io.Writer) error { return errBroken }))

	if rec.Code != http.StatusInternalServerError || strings.Contains(rec.Body.String(), "<html") {
		t.Fatalf("render(failing page) = %d %q; want 500 and no page", rec.Code, rec.Body.String())
	}
}

func TestRenderWritesHTMLWithTheStatus(t *testing.T) {
	t.Parallel()

	rec := httptest.NewRecorder()
	page := templ.Raw("<p>ok</p>")
	render(rec, httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/", nil), http.StatusTeapot, page)

	if rec.Code != http.StatusTeapot || rec.Header().Get("Content-Type") != "text/html; charset=utf-8" ||
		rec.Body.String() != "<p>ok</p>" {
		t.Fatalf("render() = %d %q %q", rec.Code, rec.Header().Get("Content-Type"), rec.Body.String())
	}
}

// Every list page answers 500 when the database does.
func TestAListPageAnswers500WhenTheDatabaseFails(t *testing.T) {
	t.Parallel()

	db, _ := txDB(t)
	b := owner(t, newNode(t, &flakyDB{db: db, failAt: 1}, lateNovember()), db)

	for _, path := range []string{eventTypesPath, rulesPath, overridesPath, eventTypesPath + "/1/edit"} {
		if resp := b.get(path); resp.code != http.StatusInternalServerError {
			t.Errorf("GET %s with the database down = %d; want 500", path, resp.code)
		}
	}
}

func TestFailedHidesTheError(t *testing.T) {
	t.Parallel()

	rec := httptest.NewRecorder()
	failed(rec)

	if rec.Code != http.StatusInternalServerError || strings.Contains(rec.Body.String(), errBroken.Error()) {
		t.Fatalf("failed() = %d %q", rec.Code, rec.Body.String())
	}
}
