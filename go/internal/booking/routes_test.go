package booking

import (
	"calendex/internal/auth"
	authqueries "calendex/internal/auth/queries"
	"calendex/internal/web"
	"context"
	"crypto/rand"
	"errors"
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
	"github.com/jackc/pgx/v5/pgconn"
)

// csrfMeta finds the layout's CSRF token.
var csrfMeta = regexp.MustCompile(`<meta name="csrf-token" content="([^"]+)">`)

// reply is what a test reads of a response.
type reply struct {
	code int
	loc  string
	body string
}

// has reports whether the body holds every one of wants.
func (r reply) has(wants ...string) bool {
	for _, want := range wants {
		if !strings.Contains(r.body, want) {
			return false
		}
	}

	return true
}

// browser drives the shell router with auth and booking mounted, as a
// browser would: a cookie jar, no redirects followed, the page's CSRF
// token sent back with every POST.
type browser struct {
	t      *testing.T
	server *httptest.Server
	client *http.Client
	csrf   string
}

// newBrowser serves w's node with its jobs, behind auth.
func newBrowser(t *testing.T, w *world) *browser {
	t.Helper()

	return serve(t, w.b, w.db, w.jobs)
}

// serve serves b with jobs behind auth over db, beside the extra routes.
func serve(t *testing.T, b *Booking, db authqueries.DBTX, jobs Jobs, extra ...func(chi.Router)) *browser {
	t.Helper()

	signIn := auth.New(auth.Config{SecretKey: "booking-test"}, db, nil)
	server := httptest.NewServer(web.NewRouter(web.Deps{
		Middleware: []func(http.Handler) http.Handler{signIn.Middleware},
		Routes:     append([]func(chi.Router){signIn.Routes(nil), b.Routes(jobs)}, extra...),
	}))
	t.Cleanup(server.Close)

	jar, _ := cookiejar.New(nil)

	return &browser{t: t, server: server, client: &http.Client{
		Jar:           jar,
		CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
	}}
}

// signIn makes the browser the owner through a real magic link.
func (b *browser) signIn(db authqueries.DBTX) {
	b.t.Helper()

	token := rand.Text()

	err := authqueries.New(db).IssueLoginToken(b.t.Context(), authqueries.IssueLoginTokenParams{
		TokenSha256: digest(token), ExpiresAt: time.Now().UTC().Add(time.Hour), Now: time.Now().UTC(),
	})
	if err != nil {
		b.t.Fatal(err)
	}

	if resp := b.get("/login/" + token); resp.code != http.StatusSeeOther || resp.loc != "/admin" {
		b.t.Fatalf("sign in = %d → %q; want 303 /admin", resp.code, resp.loc)
	}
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

// post sends the form with the CSRF token of the last page; it gets "/"
// first when no page was read yet.
func (b *browser) post(path string, form url.Values) reply {
	b.t.Helper()

	if b.csrf == "" {
		b.get("/")
	}

	if form == nil {
		form = url.Values{}
	}

	form.Set(auth.CSRFField, b.csrf)

	return b.do(http.MethodPost, path, form)
}

func TestTheBookerRoutesAreMountedAndSlugsAreOneSegment(t *testing.T) {
	w := newWorld(t)
	b := newBrowser(t, w)

	for path, want := range map[string]int{
		"/": http.StatusOK, "/intro-30": http.StatusOK, "/unknown-slug": http.StatusNotFound,
		"/Intro-30": http.StatusNotFound, "/b/unknown": http.StatusNotFound,
		"/b/unknown/reschedule": http.StatusNotFound, "/intro-30/other": http.StatusNotFound,
		loginPath: http.StatusOK, "/admin": http.StatusSeeOther,
		"/static/htmx.min.js": http.StatusOK,
	} {
		if resp := b.get(path); resp.code != want {
			t.Errorf("GET %s = %d; want %d", path, resp.code, want)
		}
	}
}

func TestSlugRoutesDoNotShadowTheOthers(t *testing.T) {
	w := newWorld(t)
	// availability refuses these slugs; the router must not reach them either.
	w.eventType("login", "Login", 0, 0, `[]`)
	w.eventType("admin", "Admin", 0, 0, `[]`)
	w.eventType("static", "Static", 0, 0, `[]`)
	b := newBrowser(t, w)

	if resp := b.get(loginPath); !resp.has(`action="/login"`) || resp.has("Login - Calendex") {
		t.Errorf("GET /login reached the slot page: %s", resp.body)
	}

	if resp := b.get("/admin"); resp.code != http.StatusSeeOther || resp.loc != loginPath {
		t.Errorf("GET /admin = %d → %q; want auth's guard, not the slot page", resp.code, resp.loc)
	}

	if resp := b.get("/static/htmx.min.js"); resp.has("Static - Calendex") {
		t.Error("GET /static/htmx.min.js reached the slot page")
	}
}

func TestRenderAnswers500WhenThePageFails(t *testing.T) {
	t.Parallel()

	rec := httptest.NewRecorder()
	failing := templ.ComponentFunc(func(context.Context, io.Writer) error { return errBoom })

	render(rec, httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/", nil), http.StatusOK, failing)

	if rec.Code != http.StatusInternalServerError || strings.Contains(rec.Body.String(), "<html") {
		t.Fatalf("render(failing) = %d %q; want 500, no half page", rec.Code, rec.Body.String())
	}
}

func TestTakenIsTheExclusionViolationOnly(t *testing.T) {
	t.Parallel()

	if !taken(errors.Join(errBoom, &pgconn.PgError{Code: "23P01"})) {
		t.Error("taken(23P01) = false")
	}

	if !taken(&pgconn.PgError{Code: deadlockDetected}) {
		t.Error("taken(40P01) = false; a deadlock left after the retries is 409, never 500")
	}

	if taken(&pgconn.PgError{Code: "23505"}) || taken(errBoom) || taken(nil) {
		t.Error("taken is true for an error other than 23P01 or 40P01")
	}

	if !deadlocked(&pgconn.PgError{Code: deadlockDetected}) || deadlocked(&pgconn.PgError{Code: "23P01"}) ||
		deadlocked(nil) {
		t.Error("deadlocked is not 40P01 alone")
	}
}
