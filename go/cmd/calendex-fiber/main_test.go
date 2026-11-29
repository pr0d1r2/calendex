package main

import (
	"bytes"
	"calendex/internal/app"
	"calendex/internal/testdb"
	"calendex/internal/web"
	"calendex/internal/web/fiberweb"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"html"
	"io"
	"maps"
	"net"
	"net/http"
	"net/http/cookiejar"
	"net/http/httptest"
	"net/url"
	"os"
	"regexp"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

func env(values map[string]string) func(string) string {
	return func(key string) string { return values[key] }
}

func TestMainExitsWithRunsStatus(t *testing.T) {
	t.Setenv("DATABASE_URL", "postgres://%zz")

	var status int

	saved := exit
	exit = func(code int) { status = code }

	t.Cleanup(func() { exit = saved })
	main()

	if status != 1 {
		t.Fatalf("main() exit status = %d; want 1 for a bad DATABASE_URL", status)
	}
}

// .:V11: the binary reads CALENDEX_ENV and refuses production without
// CALENDEX_SECRET_KEY before it touches the database.
func TestMainRefusesProductionWithoutASecret(t *testing.T) {
	t.Setenv("DATABASE_URL", "postgres://%zz")
	t.Setenv("CALENDEX_ENV", "production")
	t.Setenv("CALENDEX_SECRET_KEY", "")

	var status int

	saved := exit
	exit = func(code int) { status = code }

	t.Cleanup(func() { exit = saved })

	said := stderrOf(t, main)

	if status != 1 || !strings.Contains(said, "CALENDEX_SECRET_KEY is required") {
		t.Fatalf("main() = %d, %q; want 1 and the secret refused", status, said)
	}
}

// stderrOf is what run wrote to os.Stderr.
func stderrOf(t *testing.T, run func()) string {
	t.Helper()

	r, w, err := os.Pipe()
	if err != nil {
		t.Fatal(err)
	}

	saved := os.Stderr
	os.Stderr = w

	t.Cleanup(func() { os.Stderr = saved })
	run()

	_ = w.Close()
	said, _ := io.ReadAll(r)

	return string(said)
}

func TestWithPortDefaultsToGoFibersPort(t *testing.T) {
	t.Parallel()

	unset := withPort(env(map[string]string{"SMTP_URL": "smtp://x"}))
	if unset(portVar) != "3104" || unset("SMTP_URL") != "smtp://x" {
		t.Fatalf("withPort(no PORT) = %q, %q; want 3104 and SMTP_URL as set", unset(portVar), unset("SMTP_URL"))
	}

	if set := withPort(env(map[string]string{portVar: "4000"})); set(portVar) != "4000" {
		t.Fatalf("withPort(PORT=4000) = %q; want 4000", set(portVar))
	}
}

func freePort(t *testing.T) string {
	t.Helper()

	listener, err := (&net.ListenConfig{}).Listen(context.Background(), "tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}

	defer func() { _ = listener.Close() }()

	_, port, _ := net.SplitHostPort(listener.Addr().String())

	return port
}

func TestRunServesOnFiberUntilCancelled(t *testing.T) {
	t.Parallel()

	port := freePort(t)
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan int, 1)

	go func() {
		done <- app.Run(ctx, withPort(env(map[string]string{"DATABASE_URL": testdb.URL(t), portVar: port})),
			&bytes.Buffer{}, stack)
	}()

	url := "http://127.0.0.1:" + port + "/up"
	deadline := time.Now().Add(5 * time.Second)

	for {
		req, _ := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)

		resp, err := http.DefaultClient.Do(req)
		if err == nil {
			_ = resp.Body.Close()

			if resp.StatusCode == http.StatusOK {
				break
			}
		}

		if time.Now().After(deadline) {
			t.Fatalf("%s never answered 200", url)
		}

		time.Sleep(20 * time.Millisecond)
	}

	cancel()

	if status := <-done; status != 0 {
		t.Fatalf("app.Run() = %d after cancel; want 0", status)
	}
}

// The parity test (go V5): one script of requests, every root §I route
// and the refusals around them, played against chi and against Fiber
// over the same nodes and the same database state; each step must
// answer the same status, Location, Content-Type, Set-Cookie shape and
// body, once the random tokens are masked.

// magicToken is the owner's magic link the script redeems.
const magicToken = "parity-magic-link-token-0123456789" //nolint:gosec // a test's own link, not a credential.

// The script's paths, each used by several steps.
const (
	booker      = "/parity-30/bookings"
	bookingPage = "/b/{b}"
	moving      = "/b/{b}/reschedule"
	cancelling  = "/b/{b}/cancel"
	adminPage   = "/admin"
	typesPage   = "/admin/event_types"
	chatType    = "/admin/event_types/2"
	rulesPage   = "/admin/availability"
	daysPage    = "/admin/overrides"
	loginPage   = "/login"
	logoutPath  = "/logout"
	startAt     = "start_at"
	methodField = "_method"
	deleting    = "DELETE"
	portVar     = "PORT"
)

// step is one request of the script. {b} in path is the booking the
// script made, as that stack's 303 named it.
type step struct {
	method, path string
	form         url.Values
	header       http.Header
	noCSRF       bool // send no token, though the page had one.
}

// seen is what a step answered, masked.
type seen struct {
	status                        int
	location, ctype, cookie, body string
}

// masks hide what is random per run: CSRF tokens, booking tokens and
// the OAuth state.
//
//nolint:gochecknoglobals // fixed patterns, read only.
var masks = []struct {
	re   *regexp.Regexp
	with string
}{
	{regexp.MustCompile(`(name="csrf-token" content=")[^"]+`), "${1}CSRF"},
	{regexp.MustCompile(`(name="authenticity_token" value=")[^"]+`), "${1}CSRF"},
	{regexp.MustCompile(`/b/[A-Za-z0-9_-]{20,}`), "/b/TOKEN"},
	{regexp.MustCompile(`state=[A-Za-z0-9_-]+`), "state=STATE"},
	{regexp.MustCompile(`(_calendex_session=)[^;]+`), "${1}VALUE"},
}

func mask(s string) string {
	for _, m := range masks {
		s = m.re.ReplaceAllString(s, m.with)
	}

	return s
}

var (
	csrfMeta    = regexp.MustCompile(`<meta name="csrf-token" content="([^"]+)">`)
	bookingPath = regexp.MustCompile(`^/b/([A-Za-z0-9_-]+)$`)
)

// player plays the script against one stack, as a browser would: a
// cookie jar, no redirects followed, the last page's CSRF token sent.
type player struct {
	t       *testing.T
	base    string
	client  *http.Client
	csrf    string
	booking string
}

func newPlayer(t *testing.T, base string) *player {
	t.Helper()

	jar, _ := cookiejar.New(nil)

	return &player{t: t, base: base, client: &http.Client{
		Jar:           jar,
		CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
	}}
}

func (p *player) play(s step) seen {
	p.t.Helper()

	resp, err := p.client.Do(p.request(s))
	if err != nil {
		p.t.Fatalf("%s %s: %v", s.method, s.path, err)
	}

	body, _ := io.ReadAll(resp.Body)
	_ = resp.Body.Close()

	if m := csrfMeta.FindSubmatch(body); m != nil {
		p.csrf = html.UnescapeString(string(m[1]))
	}

	location := resp.Header.Get("Location")
	if m := bookingPath.FindStringSubmatch(location); m != nil && p.booking == "" {
		p.booking = m[1]
	}

	return seen{
		status: resp.StatusCode, location: mask(location), ctype: resp.Header.Get("Content-Type"),
		cookie: mask(strings.Join(resp.Header.Values("Set-Cookie"), "\n")), body: mask(string(body)),
	}
}

// request is s as this player sends it: its form with the last page's
// CSRF token unless s says not to, its booking in the path.
func (p *player) request(s step) *http.Request {
	p.t.Helper()

	form := url.Values{}
	maps.Copy(form, s.form)

	if s.method != http.MethodGet && s.method != http.MethodHead && !s.noCSRF {
		form.Set("authenticity_token", p.csrf)
	}

	req, err := http.NewRequestWithContext(p.t.Context(), s.method,
		p.base+strings.ReplaceAll(s.path, "{b}", p.booking), strings.NewReader(form.Encode()))
	if err != nil {
		p.t.Fatal(err)
	}

	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	maps.Copy(req.Header, s.header)

	return req
}

// reset empties the product tables, restarting their ids, and seeds an
// event type, Monday to Friday 09:00-17:00 and the owner's magic link.
func reset(t *testing.T, pool *pgxpool.Pool) {
	t.Helper()

	sum := sha256.Sum256([]byte(magicToken))

	for _, sql := range []string{
		`TRUNCATE bookings, event_types, availability_rules, date_overrides, login_tokens,
			calendar_credentials, river_job RESTART IDENTITY CASCADE`,
		`INSERT INTO event_types (slug, name, duration_min, created_at, updated_at)
			VALUES ('parity-30', 'Parity', 30, now(), now())`,
		`INSERT INTO availability_rules (weekday, start_time, end_time, created_at, updated_at)
			SELECT d, '09:00', '17:00', now(), now() FROM generate_series(1, 5) AS d`,
		`INSERT INTO login_tokens (token_sha256, expires_at, created_at, updated_at)
			VALUES ('` + hex.EncodeToString(sum[:]) + `', now() + interval '15 minutes', now(), now())`,
	} {
		_, err := pool.Exec(t.Context(), sql)
		if err != nil {
			t.Fatal(err)
		}
	}
}

// monday is the Monday at least 8 days ahead in Warsaw, and its hour h.
func monday(t *testing.T) (string, func(h int) string) {
	t.Helper()

	warsaw, err := time.LoadLocation("Europe/Warsaw")
	if err != nil {
		t.Fatal(err)
	}

	day := time.Now().In(warsaw).AddDate(0, 0, 8)
	for day.Weekday() != time.Monday {
		day = day.AddDate(0, 0, 1)
	}

	return day.Format(time.DateOnly), func(h int) string {
		return time.Date(day.Year(), day.Month(), day.Day(), h, 0, 0, 0, warsaw).UTC().Format(time.RFC3339)
	}
}

func script(t *testing.T) []step {
	t.Helper()

	week, at := monday(t)
	book := func(start, email string) url.Values {
		return url.Values{startAt: {start}, "tz": {"Europe/Warsaw"}, "name": {"Ada"}, "email": {email}}
	}
	scoped := func(scope string, pairs ...string) url.Values {
		form := url.Values{}
		for pair := range slices.Chunk(pairs, 2) {
			form.Set(scope+"["+pair[0]+"]", pair[len(pair)-1])
		}

		return form
	}
	with := func(form url.Values, key, value string) url.Values {
		form.Set(key, value)

		return form
	}

	return []step{
		{method: http.MethodGet, path: "/up"},
		{method: http.MethodGet, path: "/"},
		{method: http.MethodGet, path: "/parity-30?week=" + week + "&tz=Europe/Warsaw"},
		{method: http.MethodGet, path: "/parity-30?week=" + week + "&tz=America/New_York"},
		{method: http.MethodGet, path: "/parity-30?week=not-a-date&tz=Nowhere/Else"},
		{method: http.MethodGet, path: "/Parity-30"},
		{method: http.MethodGet, path: "/no-such-type"},
		{method: http.MethodGet, path: "/parity-30/other"},
		{method: http.MethodGet, path: "/login/"},
		{method: http.MethodHead, path: "/"},
		{method: http.MethodPost, path: booker, form: book(at(10), "ada@example.com"), noCSRF: true},
		{method: http.MethodPost, path: booker, form: book(at(10), "not-an-email")},
		{method: http.MethodPost, path: booker, form: book(at(10), "ada@example.com")},
		{method: http.MethodPost, path: booker, form: book(at(10), "bob@example.com")},
		{method: http.MethodPost, path: booker, form: book(at(11), "bob@example.com")},
		{method: http.MethodPost, path: booker, form: book(at(3), "bob@example.com")},
		{method: http.MethodPost, path: "/no-such-type/bookings", form: book(at(10), "bob@example.com")},
		{method: http.MethodGet, path: bookingPage},
		{method: http.MethodGet, path: "/b/not-a-real-token"},
		{method: http.MethodGet, path: "/b/{b}/reschedule?week=" + week},
		{method: http.MethodPost, path: moving, form: url.Values{startAt: {at(11)}}},
		{method: http.MethodPost, path: moving, form: url.Values{startAt: {"soon"}}},
		{method: http.MethodPost, path: moving, form: url.Values{startAt: {at(12)}}},
		{method: http.MethodGet, path: bookingPage},
		{method: http.MethodPost, path: cancelling, noCSRF: true},
		{method: http.MethodPost, path: cancelling},
		{method: http.MethodPost, path: cancelling},
		{method: http.MethodGet, path: bookingPage},
		{method: http.MethodGet, path: moving},
		{method: http.MethodGet, path: adminPage},
		{method: http.MethodGet, path: typesPage},
		{method: http.MethodGet, path: "/admin/no-such-page"},
		{method: http.MethodGet, path: "/oauth/callback?state=x&code=y"},
		{method: http.MethodGet, path: loginPage},
		{method: http.MethodPost, path: loginPage, form: url.Values{"email": {"someone@example.com"}}},
		{method: http.MethodGet, path: loginPage},
		{method: http.MethodGet, path: "/login/not-a-real-token"},
		{method: http.MethodGet, path: "/login/" + magicToken},
		{method: http.MethodGet, path: "/login/" + magicToken},
		{method: http.MethodGet, path: adminPage},
		{method: http.MethodGet, path: typesPage},
		{method: http.MethodGet, path: "/admin/event_types/"},
		{method: http.MethodGet, path: "/admin/event_types/new"},
		{method: http.MethodPost, path: typesPage, form: scoped("event_type", "slug", "Bad Slug", "name", "")},
		{method: http.MethodPost, path: typesPage, form: url.Values{"other": {"x"}}},
		{method: http.MethodPost, path: typesPage, form: scoped("event_type",
			"slug", "chat-15", "name", "Chat", "duration_min", "15", "questions_text", "Topic*")},
		{method: http.MethodPost, path: typesPage, form: scoped("event_type",
			"slug", "chat-15", "name", "Chat again", "duration_min", "15")},
		{method: http.MethodGet, path: typesPage},
		{method: http.MethodGet, path: "/admin/event_types/2/edit"},
		{method: http.MethodGet, path: "/admin/event_types/99/edit"},
		{method: http.MethodGet, path: "/admin/event_types/x/edit"},
		{
			method: http.MethodPost, path: chatType,
			form: with(scoped("event_type", "name", "Chat, longer", "duration_min", "45"), methodField, "patch"),
		},
		{
			method: http.MethodPost, path: chatType,
			form: with(scoped("event_type", "duration_min", "1"), methodField, "PUT"),
		},
		{method: http.MethodPost, path: chatType, form: scoped("event_type", "name", "x")},
		{method: http.MethodPost, path: chatType, form: url.Values{methodField: {deleting}}},
		{method: http.MethodPost, path: chatType, form: url.Values{methodField: {deleting}}},
		{method: http.MethodGet, path: rulesPage},
		{method: http.MethodPost, path: rulesPage, form: scoped("rule",
			"weekday", "6", "start_time", "10:00", "end_time", "12:00")},
		{method: http.MethodPost, path: rulesPage, form: scoped("rule",
			"weekday", "6", "start_time", "11:00", "end_time", "13:00")},
		{method: http.MethodPost, path: rulesPage, form: scoped("rule",
			"weekday", "9", "start_time", "13:00", "end_time", "12:00")},
		{method: http.MethodPost, path: "/admin/availability/6", form: url.Values{methodField: {"delete"}}},
		{method: http.MethodPost, path: "/admin/availability/6", form: url.Values{methodField: {"delete"}}},
		{method: http.MethodGet, path: daysPage},
		{method: http.MethodPost, path: daysPage, form: scoped("override",
			"date", week, "start_time", "09:00", "end_time", "12:00", "kind", "remove")},
		{method: http.MethodPost, path: daysPage, form: scoped("override", "date", "nope", "kind", "odd")},
		{method: http.MethodGet, path: "/parity-30?week=" + week},
		{method: http.MethodPost, path: "/admin/overrides/1", form: url.Values{methodField: {deleting}}},
		{method: http.MethodGet, path: adminPage},
		{method: http.MethodGet, path: "/admin/calendar"},
		{method: http.MethodGet, path: "/admin/calendar/connect?login_hint=owner@example.com"},
		{method: http.MethodGet, path: "/oauth/callback?state=forged&code=y"},
		{method: http.MethodGet, path: "/oauth/callback?code=y"},
		{method: http.MethodPost, path: "/admin/calendar/disconnect"},
		{method: http.MethodGet, path: "/admin/calendar"},
		{method: http.MethodGet, path: "/static/htmx.min.js"},
		{method: http.MethodGet, path: "/static/README.md"},
		{method: http.MethodGet, path: "/static/"},
		{method: http.MethodPost, path: "/static/htmx.min.js"},
		{method: http.MethodDelete, path: "/"},
		{method: http.MethodPost, path: "/up"},
		{method: http.MethodPost, path: logoutPath, header: http.Header{"Sec-Fetch-Site": {"cross-site"}}},
		{method: http.MethodPost, path: logoutPath, header: http.Header{"Origin": {"http://evil.example"}}},
		{method: http.MethodPost, path: logoutPath, noCSRF: true},
		{method: http.MethodPost, path: logoutPath, form: url.Values{"authenticity_token": {"forged"}}, noCSRF: true},
		{method: http.MethodPost, path: logoutPath},
		{method: http.MethodGet, path: adminPage},
	}
}

// serveChi serves n on chi, as cmd/calendex does.
func serveChi(t *testing.T, pool *pgxpool.Pool, n app.Nodes) string {
	t.Helper()

	server := httptest.NewServer(web.NewRouter(web.Deps{
		DB: pool, Jobs: n.Jobs, Middleware: []func(http.Handler) http.Handler{n.SignIn.Middleware}, Tables: n.Tables(),
	}))
	t.Cleanup(server.Close)

	return server.URL
}

// serveFiber serves n on Fiber, as this command does.
func serveFiber(t *testing.T, pool *pgxpool.Pool, n app.Nodes) string {
	t.Helper()

	listener, err := (&net.ListenConfig{}).Listen(t.Context(), "tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}

	srv, _ := stack(pool, n).(fiberweb.Server)

	go func() { _ = srv.Serve(listener) }()

	t.Cleanup(func() { _ = srv.Shutdown(context.Background()) })

	return "http://" + listener.Addr().String()
}

func TestChiAndFiberAnswerEveryStepAlike(t *testing.T) {
	pool, _ := testdb.Pool(t)

	n, err := app.Wire(pool, env(map[string]string{
		"CALENDEX_TIME_ZONE": "Europe/Warsaw", "CALENDEX_SECRET_KEY": "parity-secret", portVar: "3104",
		"CALENDEX_OWNER_EMAIL": "owner@example.com",
	}))
	if err != nil {
		t.Fatal(err)
	}

	steps := script(t)

	reset(t, pool)
	chi := newPlayer(t, serveChi(t, pool, n))
	want := make([]seen, len(steps))

	for i, s := range steps {
		want[i] = chi.play(s)
	}

	reset(t, pool)
	fiber := newPlayer(t, serveFiber(t, pool, n))

	for i, s := range steps {
		got := fiber.play(s)
		if got != want[i] {
			t.Errorf("step %d %s %s:\n chi   %d %q %q %q\n fiber %d %q %q %q\n chi body   %.300q\n fiber body %.300q",
				i, s.method, s.path, want[i].status, want[i].location, want[i].ctype, want[i].cookie,
				got.status, got.location, got.ctype, got.cookie, want[i].body, got.body)
		}
	}

	// The script reached what it meant to: a booking, the owner's pages.
	if chi.booking == "" || want[39].status != http.StatusOK {
		t.Fatalf("script went astray: booking %q, GET /admin as owner = %d", chi.booking, want[39].status)
	}

	refusedWithoutToken(t, steps, want)
}

// refusedWithoutToken: .:V11, a POST with no or a forged CSRF token is
// 403 on chi, so on Fiber too (fiber answered every step as chi did).
func refusedWithoutToken(t *testing.T, steps []step, want []seen) {
	t.Helper()

	for i, s := range steps {
		if s.noCSRF && want[i].status != http.StatusForbidden {
			t.Errorf("step %d %s %s %v without a valid token = %d; want 403", i, s.method, s.path, s.form, want[i].status)
		}
	}
}
