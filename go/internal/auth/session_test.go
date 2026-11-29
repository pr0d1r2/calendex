package auth

import (
	"context"
	"encoding/base64"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

func testCodec() codec { return codec{key: Config{SecretKey: "test-secret"}.signingKey()} }

// signedIn is an owner session signed in that long before noon.
func signedIn(ago time.Duration) *session {
	return &session{Owner: true, CSRF: tok, SignedIn: noon().Add(-ago).Unix()}
}

func withSession(ctx context.Context, s *session) context.Context {
	return context.WithValue(ctx, sessionKey{}, s)
}

func TestCodecReadsBackWhatItSigned(t *testing.T) {
	t.Parallel()

	in := &session{Owner: true, CSRF: "c", Values: map[string]string{"state": "s"}}

	out, ok := testCodec().decode(testCodec().encode(in))
	if !ok || !out.Owner || out.CSRF != "c" || out.Values["state"] != "s" {
		t.Fatalf("decode(encode(%+v)) = %+v, %v; want it back", in, out, ok)
	}
}

func TestCodecRefusesATamperedOrForeignCookie(t *testing.T) {
	t.Parallel()

	good := testCodec().encode(&session{CSRF: "c"})
	payload, signature, _ := strings.Cut(good, ".")
	forged := base64.RawURLEncoding.EncodeToString([]byte(`{"owner":true,"csrf":"c"}`))
	unparsable := base64.RawURLEncoding.EncodeToString([]byte("not json"))
	other := codec{key: Config{SecretKey: "other"}.signingKey()}

	for name, value := range map[string]string{
		"no signature":       payload,
		"signature not b64":  payload + ".!!",
		"payload swapped":    forged + "." + signature,
		"another key":        other.encode(&session{Owner: true}),
		"signed, not a JSON": unparsable + "." + base64.RawURLEncoding.EncodeToString(testCodec().sign(unparsable)),
	} {
		if s, ok := testCodec().decode(value); ok {
			t.Errorf("decode(%s) = %+v; want it refused", name, s)
		}
	}
}

func TestLoadStartsANewSessionWithACSRFToken(t *testing.T) {
	t.Parallel()

	s := testCodec().load("", noon())
	if s.Owner || len(s.CSRF) < 26 || !s.dirty {
		t.Fatalf("load() with no cookie = %+v; want a new, unsaved session with a token", s)
	}
}

func TestLoadReplacesAForgedCookieWithANewSession(t *testing.T) {
	t.Parallel()

	s := testCodec().load("forged.value", noon())
	if s.Owner || s.CSRF == "" || !s.dirty {
		t.Fatalf("load() with a forged cookie = %+v; want a new session", s)
	}
}

func TestLoadKeepsAValidSessionUnchanged(t *testing.T) {
	t.Parallel()

	s := testCodec().load(testCodec().encode(signedIn(time.Hour)), noon())
	if !s.Owner || s.CSRF != "tok" || s.dirty {
		t.Fatalf("load() = %+v; want the cookie's session, nothing to write back", s)
	}
}

// .:V11: the owner session ends 14 days after sign-in, the time the
// signed cookie carries; one without it has ended.
func TestLoadEndsAnOwnerSessionFourteenDaysAfterSignIn(t *testing.T) {
	t.Parallel()

	if s := testCodec().load(testCodec().encode(signedIn(SessionAge-time.Second)), noon()); !s.Owner {
		t.Fatal("an owner session a second short of 14 days ended; want it on")
	}

	for name, old := range map[string]*session{
		"14 days":      signedIn(SessionAge),
		"no sign-in":   {Owner: true, CSRF: tok},
		"30 days, too": signedIn(30 * 24 * time.Hour),
	} {
		s := testCodec().load(testCodec().encode(old), noon())
		if s.Owner || s.CSRF == tok || !s.dirty {
			t.Errorf("load(%s) = %+v; want a new session, written back", name, s)
		}
	}
}

func TestLoadMovesTheFlashToThisRequestOnly(t *testing.T) {
	t.Parallel()

	value := testCodec().encode(&session{CSRF: tok, Flash: map[string]string{"notice": "hi"}})

	s := testCodec().load(value, noon())
	if s.flash["notice"] != "hi" || s.Flash != nil || !s.dirty {
		t.Fatalf("load() = %+v; want the flash shown now and cleared from the cookie", s)
	}
}

func TestCookieIsHttpOnlyLaxForTheWholeSite(t *testing.T) {
	t.Parallel()

	c := testCodec().cookie(&session{CSRF: "c"})
	if c.Name != CookieName || c.Path != "/" || !c.HttpOnly || c.SameSite != http.SameSiteLaxMode || c.MaxAge != 0 ||
		c.Secure {
		t.Fatalf("cookie() = %+v; want %s, path /, HttpOnly, SameSite=Lax, browser session, plain http", c, CookieName)
	}
}

// .:V11: in production the cookie goes over HTTPS only.
func TestTheProductionCookieIsSecure(t *testing.T) {
	t.Parallel()

	a := New(Config{SecretKey: "k", Production: true}, nil, nil)
	if c := a.codec.cookie(&session{CSRF: "c"}); !c.Secure {
		t.Fatalf("production cookie() = %+v; want Secure", c)
	}
}

func TestResetIsANewSessionWithANewToken(t *testing.T) {
	t.Parallel()

	s := &session{Owner: true, CSRF: "old", Flash: map[string]string{"a": "b"}, Values: map[string]string{"k": "v"}}
	s.reset()

	if s.Owner || s.CSRF == "old" || s.CSRF == "" || s.Flash != nil || s.Values != nil || !s.dirty {
		t.Fatalf("reset() = %+v; want an empty, unsaved session with a new token", s)
	}
}

func TestAccessorsOffAnyRequestAreEmpty(t *testing.T) {
	t.Parallel()

	ctx := t.Context()
	if Owner(ctx) || CSRFToken(ctx) != "" || Flash(ctx, "notice") != "" || Value(ctx, "k") != "" {
		t.Fatal("session accessors outside Middleware are not empty")
	}

	SetFlash(ctx, "notice", "lost")
	SetValue(ctx, "k", "lost")
}

func TestAccessorsReadTheRequestSession(t *testing.T) {
	t.Parallel()

	s := &session{Owner: true, CSRF: tok, flash: map[string]string{"notice": "hi"}}
	ctx := withSession(t.Context(), s)

	if !Owner(ctx) || CSRFToken(ctx) != "tok" || Flash(ctx, "notice") != "hi" {
		t.Fatalf("accessors read %v %q %q; want the session's", Owner(ctx), CSRFToken(ctx), Flash(ctx, "notice"))
	}
}

func TestSetFlashKeepsItForTheNextRequest(t *testing.T) {
	t.Parallel()

	s := &session{}
	ctx := withSession(t.Context(), s)
	SetFlash(ctx, "notice", "one")
	SetFlash(ctx, "alert", "two")

	if s.Flash["notice"] != "one" || s.Flash["alert"] != "two" || Flash(ctx, "notice") != "" || !s.dirty {
		t.Fatalf("SetFlash() left %+v; want both kinds saved for the next request, not shown now", s)
	}
}

func TestSetValueKeepsItInTheSession(t *testing.T) {
	t.Parallel()

	s := &session{}
	ctx := withSession(t.Context(), s)
	SetValue(ctx, "state", "s1")
	SetValue(ctx, "other", "s2")

	if Value(ctx, "state") != "s1" || Value(ctx, "other") != "s2" || !s.dirty {
		t.Fatalf("SetValue() left %+v; want both values saved", s)
	}
}

func TestSessionWriterSetsTheCookieOnceWhenChanged(t *testing.T) {
	t.Parallel()

	rec := httptest.NewRecorder()
	cookie := testCodec().cookie(&session{CSRF: "c"}).String()
	w := &sessionWriter{ResponseWriter: rec, cookie: func() string { return cookie }}

	_, _ = w.Write([]byte("a"))
	_, _ = w.Write([]byte("b"))
	w.WriteHeader(http.StatusTeapot)

	cookies := rec.Result().Cookies()
	if rec.Code != http.StatusOK || rec.Body.String() != "ab" || len(cookies) != 1 || cookies[0].Name != CookieName {
		t.Fatalf("sessionWriter wrote %d %q, cookies %v; want 200 \"ab\" and one session cookie", rec.Code,
			rec.Body.String(), cookies)
	}
}

func TestSessionWriterLeavesAnUnchangedSessionAlone(t *testing.T) {
	t.Parallel()

	rec := httptest.NewRecorder()
	w := &sessionWriter{ResponseWriter: rec, cookie: func() string { return "" }}
	w.WriteHeader(http.StatusNoContent)

	if rec.Code != http.StatusNoContent || len(rec.Result().Cookies()) != 0 {
		t.Fatalf("sessionWriter = %d, cookies %v; want 204 and no cookie", rec.Code, rec.Result().Cookies())
	}

	if w.Unwrap() != rec {
		t.Fatal("Unwrap() is not the wrapped writer")
	}
}
