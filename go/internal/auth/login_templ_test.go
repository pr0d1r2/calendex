package auth

import (
	"strings"
	"testing"
)

func renderPage(t *testing.T, notice string, s *session) string {
	t.Helper()

	var page strings.Builder

	err := LoginPage(notice).Render(withSession(t.Context(), s), &page)
	if err != nil {
		t.Fatal(err)
	}

	return page.String()
}

// Root §I: the email field posts to /login; ids per the rails auth README.
func TestLoginPagePostsTheEmailFieldToLogin(t *testing.T) {
	t.Parallel()

	page := renderPage(t, "", &session{CSRF: tok})
	for _, want := range []string{
		"<title>Sign in - Calendex</title>",
		"<h1>Sign in</h1>",
		`<form id="login-form" action="/login" method="post">`,
		`<label for="email">Email</label>`,
		`<input type="email" id="email" name="email" required autocomplete="email">`,
		`<input type="submit" value="Email me a sign-in link">`,
	} {
		if !strings.Contains(page, want) {
			t.Errorf("LoginPage lacks %s in %s", want, page)
		}
	}
}

// .:V11: the form carries the session's CSRF token.
func TestLoginPageCarriesTheCSRFToken(t *testing.T) {
	t.Parallel()

	page := renderPage(t, "", &session{CSRF: tok})
	if !strings.Contains(page, `<input type="hidden" name="authenticity_token" value="tok">`) {
		t.Fatalf("LoginPage lacks the authenticity_token field: %s", page)
	}
}

func TestLoginPageShowsNoNoticeByDefault(t *testing.T) {
	t.Parallel()

	if page := renderPage(t, "", &session{}); strings.Contains(page, "login-notice") {
		t.Fatalf("LoginPage has a notice with none given: %s", page)
	}
}

func TestLoginPageShowsTheNoticeEscaped(t *testing.T) {
	t.Parallel()

	page := renderPage(t, "<b>sent</b>", &session{})
	if !strings.Contains(page, `<p id="login-notice">&lt;b&gt;sent&lt;/b&gt;</p>`) {
		t.Fatalf("LoginPage lacks the escaped notice: %s", page)
	}
}
