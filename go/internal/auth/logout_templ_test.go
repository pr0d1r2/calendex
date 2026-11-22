package auth

import (
	"strings"
	"testing"
)

// Root §I: the sign-out button posts to /logout, id per the rails auth README.
func TestLogoutFormPostsToLogoutWithTheCSRFToken(t *testing.T) {
	t.Parallel()

	var form strings.Builder

	err := LogoutForm().Render(withSession(t.Context(), &session{CSRF: tok}), &form)
	if err != nil {
		t.Fatal(err)
	}

	want := `<form id="logout-form" action="/logout" method="post">` +
		`<input type="hidden" name="authenticity_token" value="tok">` +
		`<button type="submit">Sign out</button></form>`
	if form.String() != want {
		t.Fatalf("LogoutForm() = %s; want %s", form.String(), want)
	}
}

func TestCSRFInputIsTheHiddenTokenField(t *testing.T) {
	t.Parallel()

	var field strings.Builder

	err := CSRFInput().Render(withSession(t.Context(), &session{CSRF: `a"b`}), &field)
	if err != nil || field.String() != `<input type="hidden" name="authenticity_token" value="a&#34;b">` {
		t.Fatalf("CSRFInput() = %s, %v; want the escaped hidden field", field.String(), err)
	}
}
