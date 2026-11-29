package auth

import (
	"context"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"net/http"
	"strings"
	"time"
)

// CookieName is the session cookie: signed, not stored server side.
const CookieName = "_calendex_session"

// SessionAge is how long an owner session lasts after sign-in (.:V11):
// the cookie carries the sign-in time, signed, and the gate ends the
// session once it is this old, whatever the browser keeps.
const SessionAge = 14 * 24 * time.Hour

// session is what the cookie holds (rails auth README): the owner flag,
// the CSRF token, the flash for the next request and values other nodes
// keep, such as the OAuth state (.:V10), and when the owner signed in
// (Unix seconds, .:V11). No session table.
type session struct {
	Owner    bool              `json:"owner,omitempty"`
	SignedIn int64             `json:"iat,omitempty"`
	CSRF     string            `json:"csrf,omitempty"`
	Flash    map[string]string `json:"flash,omitempty"`
	Values   map[string]string `json:"values,omitempty"`

	flash map[string]string // the flash the previous request set, shown now.
	dirty bool              // the cookie must be written back.
}

type sessionKey struct{}

// codec signs and reads the session cookie with HMAC-SHA256; secure
// marks the cookie Secure (production).
type codec struct {
	key    []byte
	secure bool
}

// encode is base64url(JSON) "." base64url(HMAC of that).
func (c codec) encode(s *session) string {
	body, _ := json.Marshal(s) //nolint:errchkjson // strings, bools and string maps always marshal.
	payload := base64.RawURLEncoding.EncodeToString(body)

	return payload + "." + base64.RawURLEncoding.EncodeToString(c.sign(payload))
}

// decode is the session a cookie value holds, or false when the value is
// malformed or its signature is not this key's.
func (c codec) decode(value string) (*session, bool) {
	payload, signature, found := strings.Cut(value, ".")
	if !found {
		return nil, false
	}

	mac, err := base64.RawURLEncoding.DecodeString(signature)
	if err != nil || !hmac.Equal(mac, c.sign(payload)) {
		return nil, false
	}

	body, _ := base64.RawURLEncoding.DecodeString(payload) // signed, so ours.

	var s session

	err = json.Unmarshal(body, &s)
	if err != nil {
		return nil, false
	}

	return &s, true
}

func (c codec) sign(payload string) []byte {
	mac := hmac.New(sha256.New, c.key)
	_, _ = mac.Write([]byte(payload))

	return mac.Sum(nil)
}

// load is the session of a cookie value at now: the cookie's when it
// verifies and, if the owner's, was signed in less than SessionAge ago;
// else a new one. A CSRF token is made when there is none, and the flash
// the last request set moves to this one, so either change writes the
// cookie.
func (c codec) load(value string, now time.Time) *session {
	s := &session{}

	if read, ok := c.decode(value); ok && !read.expired(now) {
		s = read
	}

	if s.CSRF == "" {
		s.CSRF = rand.Text()
		s.dirty = true
	}

	if len(s.Flash) > 0 {
		s.flash, s.Flash = s.Flash, nil
		s.dirty = true
	}

	return s
}

// expired reports whether s is an owner session signed in SessionAge or
// more before now; one without a sign-in time has ended too.
func (s *session) expired(now time.Time) bool {
	return s.Owner && now.Sub(time.Unix(s.SignedIn, 0)) >= SessionAge
}

// cookie is the Set-Cookie for s: the whole site, no script access, sent
// on top-level links (the mailed magic link), ended by the browser.
// Secure in production only: locally the build serves plain http (root
// C3), where a Secure cookie would never come back.
func (c codec) cookie(s *session) *http.Cookie {
	return &http.Cookie{ //nolint:gosec // HttpOnly and SameSite are set; Secure is, in production.
		Name:     CookieName,
		Value:    c.encode(s),
		Path:     "/",
		HttpOnly: true,
		Secure:   c.secure,
		SameSite: http.SameSiteLaxMode,
	}
}

// reset empties s and gives it a new CSRF token, as Rails reset_session:
// login and logout both start a fresh session (rails auth README).
func (s *session) reset() {
	*s = session{CSRF: rand.Text(), dirty: true}
}

func current(ctx context.Context) *session {
	s, _ := ctx.Value(sessionKey{}).(*session)
	if s == nil {
		return &session{}
	}

	return s
}

// Owner reports whether the request's session is the owner's (.:V11).
func Owner(ctx context.Context) bool { return current(ctx).Owner }

// CSRFToken is the request's CSRF token, which a form sends back as the
// authenticity_token field or a script as the X-CSRF-Token header.
func CSRFToken(ctx context.Context) string { return current(ctx).CSRF }

// Flash is the message of kind the previous request set with SetFlash.
func Flash(ctx context.Context, kind string) string { return current(ctx).flash[kind] }

// SetFlash keeps message as kind for the next request only, as a Rails
// flash; set it before the response is written.
func SetFlash(ctx context.Context, kind, message string) {
	s := current(ctx)
	if s.Flash == nil {
		s.Flash = map[string]string{}
	}

	s.Flash[kind] = message
	s.dirty = true
}

// Value is the session value under key, "" when unset.
func Value(ctx context.Context, key string) string { return current(ctx).Values[key] }

// SetValue keeps value under key until the session is reset; set it
// before the response is written.
func SetValue(ctx context.Context, key, value string) {
	s := current(ctx)
	if s.Values == nil {
		s.Values = map[string]string{}
	}

	s.Values[key] = value
	s.dirty = true
}

// sessionWriter writes the session cookie, when it changed, just before
// the response's header goes out.
type sessionWriter struct {
	http.ResponseWriter

	cookie  func() string
	written bool
}

func (w *sessionWriter) WriteHeader(status int) {
	if !w.written {
		w.written = true

		if cookie := w.cookie(); cookie != "" {
			w.Header().Add("Set-Cookie", cookie)
		}
	}

	w.ResponseWriter.WriteHeader(status)
}

func (w *sessionWriter) Write(body []byte) (int, error) {
	if !w.written {
		w.WriteHeader(http.StatusOK)
	}

	return w.ResponseWriter.Write(body) //nolint:wrapcheck // the writer's own error, said as is.
}

// Unwrap lets http.ResponseController reach the underlying writer.
func (w *sessionWriter) Unwrap() http.ResponseWriter { return w.ResponseWriter }
