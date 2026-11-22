package calendar

import (
	"errors"
	"net/http"
	"net/url"
	"strings"
	"testing"
)

func TestAuthorizeURLAsksACodeOfflineWithConsentAndTheState(t *testing.T) {
	t.Parallel()

	c := New(testConfig("http://g"), nil)
	got := c.authorizeURL("st-1", "")

	base, raw, _ := strings.Cut(got, "?")
	query, _ := url.ParseQuery(raw)
	want := url.Values{
		fieldClientID: {DefaultClientID}, "redirect_uri": {redirectURI},
		"response_type": {fieldCode}, "scope": {Scope}, "access_type": {"offline"}, "prompt": {"consent"},
		"state": {"st-1"},
	}

	if base != "http://g/o/oauth2/v2/auth" || query.Encode() != want.Encode() {
		t.Fatalf("authorizeURL() = %s; want %s?%s", got, "http://g/o/oauth2/v2/auth", want.Encode())
	}
}

func TestAuthorizeURLPassesTheLoginHintOn(t *testing.T) {
	t.Parallel()

	_, raw, _ := strings.Cut(New(testConfig("http://g"), nil).authorizeURL("st-1", expiredHint), "?")
	if query, _ := url.ParseQuery(raw); query.Get("login_hint") != expiredHint {
		t.Fatalf("authorizeURL(hint) query = %s; want login_hint=expired", raw)
	}
}

func TestScopeIsCalendarEventsAndFreeBusy(t *testing.T) {
	t.Parallel()

	if Scope != "https://www.googleapis.com/auth/calendar.events https://www.googleapis.com/auth/calendar.freebusy" {
		t.Fatalf("Scope = %q", Scope)
	}
}

// formOf is the form a recorded request posted.
func formOf(t *testing.T, call seen) url.Values {
	t.Helper()

	form, err := url.ParseQuery(call.body)
	if err != nil {
		t.Fatal(err)
	}

	return form
}

func TestExchangeTradesTheCodeWithTheClientsCredentials(t *testing.T) {
	t.Parallel()

	g := newGoogle(t)

	tok, err := New(testConfig(g.server.URL), nil).exchange(t.Context(), fakeCode)
	if err != nil || tok != (token{AccessToken: freshToken, ExpiresIn: 3599, RefreshToken: fakeRefresh}) {
		t.Fatalf("exchange() = %+v, %v; want token.json", tok, err)
	}

	want := url.Values{
		fieldGrantType: {"authorization_code"}, fieldCode: {fakeCode},
		"redirect_uri": {redirectURI},
		fieldClientID:  {DefaultClientID}, "client_secret": {DefaultClientSecret},
	}
	if form := formOf(t, g.taken(tokenRoute)[0]); form.Encode() != want.Encode() {
		t.Fatalf("exchange() posted %s; want %s", form.Encode(), want.Encode())
	}
}

func TestRefreshGrantsWithTheRefreshToken(t *testing.T) {
	t.Parallel()

	g := newGoogle(t)

	_, err := New(testConfig(g.server.URL), nil).refresh(t.Context(), storedRefresh)
	if err != nil {
		t.Fatal(err)
	}

	want := url.Values{
		fieldGrantType: {fieldRefreshToken}, fieldRefreshToken: {storedRefresh},
		fieldClientID: {DefaultClientID}, "client_secret": {DefaultClientSecret},
	}
	if form := formOf(t, g.taken(tokenRoute)[0]); form.Encode() != want.Encode() {
		t.Fatalf("refresh() posted %s; want %s", form.Encode(), want.Encode())
	}
}

func TestRevokePostsTheToken(t *testing.T) {
	t.Parallel()

	g := newGoogle(t)

	err := New(testConfig(g.server.URL), nil).revoke(t.Context(), fakeRefresh)
	if err != nil || formOf(t, g.taken(revokeRoute)[0]).Get("token") != fakeRefresh {
		t.Fatalf("revoke() = %v, posted %v; want token=%s", err, g.taken(revokeRoute), fakeRefresh)
	}
}

func TestARefusedGrantIsErrGoogle(t *testing.T) {
	t.Parallel()

	g := newGoogle(t)
	g.set(tokenRoute, http.StatusBadRequest, []byte(`{"error":"invalid_grant"}`))

	_, err := New(testConfig(g.server.URL), nil).exchange(t.Context(), "other")
	if !errors.Is(err, ErrGoogle) || !strings.HasSuffix(err.Error(), "Google answered 400") {
		t.Fatalf("exchange() error = %v; want ErrGoogle, Google answered 400", err)
	}
}

func TestAGrantOfAnotherShapeIsErrGoogle(t *testing.T) {
	t.Parallel()

	g := newGoogle(t)
	g.set(tokenRoute, http.StatusOK, []byte(`{"access_token":1}`))

	_, err := New(testConfig(g.server.URL), nil).refresh(t.Context(), storedRefresh)
	if !errors.Is(err, ErrGoogle) {
		t.Fatalf("refresh() error = %v; want ErrGoogle", err)
	}
}

func TestOAuthCallsToABadBaseAreErrGoogle(t *testing.T) {
	t.Parallel()

	c := New(testConfig(badURL), nil)
	_, grantErr := c.exchange(t.Context(), fakeCode)
	revokeErr := c.revoke(t.Context(), fakeRefresh)

	if !errors.Is(grantErr, ErrGoogle) || !errors.Is(revokeErr, ErrGoogle) {
		t.Fatalf("OAuth to a bad base = %v, %v; want ErrGoogle", grantErr, revokeErr)
	}
}

func TestOAuthCallsToAnUnreachableGoogleAreErrGoogle(t *testing.T) {
	t.Parallel()

	g := newGoogle(t)
	g.server.Close()

	err := New(testConfig(g.server.URL), nil).revoke(t.Context(), fakeRefresh)
	if !errors.Is(err, ErrGoogle) {
		t.Fatalf("revoke() error = %v; want ErrGoogle", err)
	}
}
