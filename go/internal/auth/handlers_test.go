package auth

import (
	"calendex/internal/testdb"
	"context"
	"io"
	"net/http"
	"net/url"
	"regexp"
	"strconv"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/a-h/templ"
	"github.com/riverqueue/river"
	"github.com/riverqueue/river/riverdriver/riverpgxv5"
)

// ask posts the login form for email, as a browser does after GET /login.
func ask(b *browser, email string) reply {
	b.get(loginPath)

	return b.post(loginPath, url.Values{emailField: {email}})
}

// work runs every magic-link job jobs took, as River would.
func work(t *testing.T, a *Auth, jobs *fakeJobs) {
	t.Helper()

	for _, args := range jobs.taken() {
		link, _ := args.(MagicLinkArgs)

		err := (&magicLinkWorker{auth: a}).Work(t.Context(), &river.Job[MagicLinkArgs]{Args: link})
		if err != nil {
			t.Fatal(err)
		}
	}
}

// mailedToken is the token in the last magic link sent.
func mailedToken(t *testing.T, mailer *fakeMailer) string {
	t.Helper()

	logins := mailer.logins()
	if len(logins) == 0 {
		t.Fatal("no magic link was mailed")
	}

	return logins[len(logins)-1].URL[strings.LastIndex(logins[len(logins)-1].URL, "/")+1:]
}

func TestGetLoginShowsTheEmailForm(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())
	b := newBrowser(t, a, &fakeJobs{})

	resp := b.get(loginPath)
	if resp.code != http.StatusOK || !strings.Contains(b.last, `id="login-form"`) ||
		strings.Contains(b.last, "login-notice") {
		t.Fatalf("GET /login = %d %s; want 200, the form, no notice", resp.code, b.last)
	}

	if resp.ctype != "text/html; charset=utf-8" {
		t.Fatalf("GET /login Content-Type = %q; want HTML", resp.ctype)
	}
}

func TestPostLoginSendsTheOwnerBackWith303(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())

	resp := ask(newBrowser(t, a, &fakeJobs{}), owner)
	if resp.code != http.StatusSeeOther || resp.loc != loginPath {
		t.Fatalf("POST /login = %d → %q; want 303 /login", resp.code, resp.loc)
	}
}

// .:V9: the same answer, and the same notice, whatever the email.
func TestPostLoginAnswersAnyOtherAddressTheSame(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())
	answer := func(email string) [3]string {
		b := newBrowser(t, a, &fakeJobs{})
		resp := ask(b, email)
		b.get(resp.loc)

		return [3]string{strconv.Itoa(resp.code), resp.loc, regexp.MustCompile(`<p id="login-notice">[^<]*</p>`).
			FindString(b.last)}
	}

	ownerAnswer, strangerAnswer := answer(owner), answer("stranger@example.com")
	if ownerAnswer != strangerAnswer || !strings.Contains(ownerAnswer[2], "a sign-in link is on its way") {
		t.Fatalf("POST /login answered %v for the owner, %v for a stranger; want the same, with the notice",
			ownerAnswer, strangerAnswer)
	}
}

func TestTheSentNoticeShowsOnce(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())
	b := newBrowser(t, a, &fakeJobs{})
	ask(b, "stranger@example.com")
	b.get(loginPath)
	b.get(loginPath)

	if strings.Contains(b.last, "login-notice") {
		t.Fatalf("the notice is still there two pages later: %s", b.last)
	}
}

func TestPostLoginLeavesTheDecisionToTheJobForEveryAddress(t *testing.T) {
	t.Parallel()

	a, mailer := newAuth(t, noon())
	jobs := &fakeJobs{}
	b := newBrowser(t, a, jobs)
	ask(b, "stranger@example.com")
	ask(b, owner)

	want := []any{MagicLinkArgs{Email: "stranger@example.com"}, MagicLinkArgs{Email: owner}}
	if got := jobs.taken(); len(got) != 2 || got[0] != want[0] || got[1] != want[1] {
		t.Fatalf("POST /login enqueued %v; want %v", got, want)
	}

	if len(mailer.logins()) != 0 {
		t.Fatal("POST /login mailed in the request; want the job to")
	}
}

func TestPostLoginWithoutAnEmailFieldAnswersTheSame(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())
	jobs := &fakeJobs{}
	b := newBrowser(t, a, jobs)
	b.get(loginPath)

	resp := b.post(loginPath, nil)
	if resp.code != http.StatusSeeOther || resp.loc != loginPath || len(jobs.taken()) != 1 {
		t.Fatalf("POST /login without email = %d → %q, %d jobs; want 303 /login and a job", resp.code,
			resp.loc, len(jobs.taken()))
	}
}

func TestPostLoginMailsTheOwnerAndNoOneElse(t *testing.T) {
	t.Parallel()

	a, mailer := newAuth(t, noon())
	jobs := &fakeJobs{}
	b := newBrowser(t, a, jobs)
	ask(b, owner)
	ask(b, "stranger@example.com")
	work(t, a, jobs)

	if logins := mailer.logins(); len(logins) != 1 || logins[0].Email != owner {
		t.Fatalf("mailed %v; want one link, to the owner", logins)
	}
}

func TestPostLoginWithoutATokenEnqueuesNothing(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())
	jobs := &fakeJobs{}

	resp := newBrowser(t, a, jobs).do(http.MethodPost, loginPath, url.Values{emailField: {owner}}, nil)
	if resp.code != http.StatusForbidden || len(jobs.taken()) != 0 {
		t.Fatalf("POST /login without a token = %d, %d jobs; want 403 and none", resp.code, len(jobs.taken()))
	}
}

func TestPostLoginIs500WhenTheJobCannotBeQueued(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())

	if resp := ask(newBrowser(t, a, &fakeJobs{err: errBoom}), owner); resp.code != http.StatusInternalServerError {
		t.Fatalf("POST /login with the queue down = %d; want 500", resp.code)
	}
}

// The real River client: the job row holds the address, never a token.
func TestPostLoginQueuesTheJobOnItsOwnRiverQueue(t *testing.T) {
	t.Parallel()

	pool, counter := testdb.Pool(t)

	client, err := river.NewClient(riverpgxv5.New(pool), &river.Config{})
	if err != nil {
		t.Fatal(err)
	}

	a, _ := newAuth(t, noon())
	b := newBrowser(t, a, client)
	email := "river-" + time.Now().Format("150405.000000000") + "@example.com"

	b.get(loginPath)

	before := counter.Count()

	b.post(loginPath, url.Values{emailField: {email}})

	// River's insert: its own transaction around the job row and notify.
	if counter.Count()-before != 5 {
		t.Fatalf("POST /login sent %d queries; budget is River's insert, 5", counter.Count()-before)
	}

	var queue, kind, args string

	err = pool.QueryRow(t.Context(), "SELECT queue, kind, args::text FROM river_job WHERE args->>'email' = $1",
		email).Scan(&queue, &kind, &args)
	if err != nil || queue != MagicLinkQueue || kind != MagicLinkQueue || args != `{"email": "`+email+`"}` {
		t.Fatalf("river_job = %q %q %s, %v; want the address alone on %s", queue, kind, args, err, MagicLinkQueue)
	}
}

func TestTheMailedLinkSignsTheOwnerInAndGoesTo303Admin(t *testing.T) {
	t.Parallel()

	a, mailer := newAuth(t, noon())
	jobs := &fakeJobs{}
	b := newBrowser(t, a, jobs)
	ask(b, owner)
	work(t, a, jobs)

	resp := b.get("/login/" + mailedToken(t, mailer))
	if resp.code != http.StatusSeeOther || resp.loc != adminPath {
		t.Fatalf("GET /login/:token = %d → %q; want 303 /admin", resp.code, resp.loc)
	}

	if resp := b.get(adminPath); resp.code != http.StatusOK {
		t.Fatalf("GET /admin after the link = %d; want 200, signed in", resp.code)
	}
}

// .:V11: signed in at noon, the owner is still in 14 days less a
// second later, and sent to /login at 14 days.
func TestTheOwnerSessionEndsFourteenDaysAfterSignIn(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())

	var clock atomic.Int64

	clock.Store(noon().Unix())

	a.now = func() time.Time { return time.Unix(clock.Load(), 0).UTC() }
	b := newBrowser(t, a, &fakeJobs{})
	b.signIn(t, a)

	clock.Store(noon().Add(SessionAge - time.Second).Unix())

	if resp := b.get(adminPath); resp.code != http.StatusOK {
		t.Fatalf("GET /admin 14 days less a second on = %d; want 200", resp.code)
	}

	clock.Store(noon().Add(SessionAge).Unix())

	if resp := b.get(adminPath); resp.code != http.StatusSeeOther || resp.loc != loginPath {
		t.Fatalf("GET /admin 14 days on = %d → %q; want 303 /login", resp.code, resp.loc)
	}
}

func TestSignInStartsAFreshSession(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())
	b := newBrowser(t, a, &fakeJobs{})
	b.get(loginPath)
	before := b.formToken()
	b.signIn(t, a)
	b.get(loginPath)

	if b.formToken() == before {
		t.Fatal("the CSRF token survived sign-in; want a new session")
	}
}

func TestTheLinkWorksOnce(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())
	token := issued(t, a)
	newBrowser(t, a, &fakeJobs{}).get("/login/" + token)

	again := newBrowser(t, a, &fakeJobs{})
	if resp := again.get("/login/" + token); resp.code != http.StatusGone {
		t.Fatalf("GET /login/:token again = %d; want 410", resp.code)
	}

	if resp := again.get(adminPath); resp.code != http.StatusSeeOther {
		t.Fatalf("GET /admin after a used link = %d; want 303, not signed in", resp.code)
	}
}

func TestALink15MinutesOldIsGone(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())
	token := issued(t, a)
	a.now = func() time.Time { return noon().Add(15 * time.Minute) }

	if resp := newBrowser(t, a, &fakeJobs{}).get("/login/" + token); resp.code != http.StatusGone {
		t.Fatalf("GET /login/:token at 15 minutes = %d; want 410", resp.code)
	}
}

func TestAnUnknownLinkIs410WithTheFormToAskAgain(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())
	b := newBrowser(t, a, &fakeJobs{})

	resp := b.get("/login/nope")
	if resp.code != http.StatusGone || !strings.Contains(b.last, `id="login-form"`) ||
		!strings.Contains(b.last, "Ask for a new one.") {
		t.Fatalf("GET /login/nope = %d %s; want 410, the form and the notice", resp.code, b.last)
	}
}

func TestRedeemingIs500WhenTheDatabaseFails(t *testing.T) {
	t.Parallel()

	a := New(Config{SecretKey: "k"}, brokenPool(t), &fakeMailer{})

	if resp := newBrowser(t, a, &fakeJobs{}).get("/login/x"); resp.code != http.StatusInternalServerError {
		t.Fatalf("GET /login/:token with the database down = %d; want 500", resp.code)
	}
}

func TestLogoutEndsTheOwnerSessionWith303Login(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())
	b := newBrowser(t, a, &fakeJobs{})
	b.signIn(t, a)
	b.get(loginPath)

	resp := b.post("/logout", nil)
	if resp.code != http.StatusSeeOther || resp.loc != loginPath {
		t.Fatalf("POST /logout = %d → %q; want 303 /login", resp.code, resp.loc)
	}

	if resp := b.get(adminPath); resp.code != http.StatusSeeOther {
		t.Fatalf("GET /admin after logout = %d; want 303", resp.code)
	}
}

func TestLogoutAnswersTheSameWithoutASession(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())
	b := newBrowser(t, a, &fakeJobs{})
	b.get(loginPath)

	if resp := b.post("/logout", nil); resp.code != http.StatusSeeOther || resp.loc != loginPath {
		t.Fatalf("POST /logout without a session = %d → %q; want 303 /login", resp.code, resp.loc)
	}
}

func TestLogoutWithoutATokenIsRefusedAndKeepsTheSession(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())
	b := newBrowser(t, a, &fakeJobs{})
	b.signIn(t, a)

	if resp := b.do(http.MethodPost, "/logout", nil, nil); resp.code != http.StatusForbidden {
		t.Fatalf("POST /logout without a token = %d; want 403", resp.code)
	}

	if resp := b.get(adminPath); resp.code != http.StatusOK {
		t.Fatalf("GET /admin after a refused logout = %d; want 200, still signed in", resp.code)
	}
}

// As htmx or a script sends it: the page's meta token as X-CSRF-Token.
func TestLogoutWithTheMetaTokenHeaderEndsTheSession(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())
	b := newBrowser(t, a, &fakeJobs{})
	b.signIn(t, a)
	b.get(loginPath)

	resp := b.do(http.MethodPost, "/logout", nil, http.Header{CSRFHeader: {b.metaToken()}})
	if resp.code != http.StatusSeeOther || b.get(adminPath).code != http.StatusSeeOther {
		t.Fatalf("POST /logout with X-CSRF-Token = %d; want 303 and the session gone", resp.code)
	}
}

func TestRenderIs500WhenThePageFails(t *testing.T) {
	t.Parallel()

	broken := templ.ComponentFunc(func(context.Context, io.Writer) error { return errBoom })
	resp := page(http.StatusOK, broken).Resolve(t.Context(), http.MethodGet)

	if resp.Status != http.StatusInternalServerError || string(resp.Body) != "could not render the page\n" {
		t.Fatalf("page(failing page) = %d %q; want 500", resp.Status, resp.Body)
	}
}
