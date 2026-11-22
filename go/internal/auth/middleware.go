package auth

import (
	"calendex/internal/web"
	"context"
	"crypto/subtle"
	"net/http"
	"strings"
)

// The CSRF token's names: the hidden form field and the header a script
// sends the page's <meta name="csrf-token"> value in (rails auth README).
const (
	CSRFField  = "authenticity_token"
	CSRFHeader = "X-CSRF-Token"
)

// Middleware is the session, CSRF and admin guard every route sits
// behind; cmd/calendex mounts it on the whole router. In order: the
// cookie's session (or a new one) goes on the request; a state change
// whose token does not match is refused with 403 (.:V11); /admin and
// /admin/* without the owner's session get 303 /login (auth:V2).
func (a *Auth) Middleware(next http.Handler) http.Handler {
	guarded := guardAdmin(next)
	checked := http.NewCrossOriginProtection().Handler(csrf(guarded))

	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		s := a.codec.load(r)
		ctx := web.WithCSRFToken(context.WithValue(r.Context(), sessionKey{}, s), s.CSRF)
		out := &sessionWriter{ResponseWriter: w, codec: a.codec, session: s}

		checked.ServeHTTP(out, r.WithContext(ctx))

		if !out.written {
			out.WriteHeader(http.StatusOK)
		}
	})
}

// RequireOwner sends a request without the owner's session to /login with
// 303 before next runs (auth:V2, .:V11). Middleware applies it to /admin
// and /admin/*; a node may wrap any other owner-only route in it.
func RequireOwner(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if !Owner(r.Context()) {
			http.Redirect(w, r, "/login", http.StatusSeeOther)

			return
		}

		next.ServeHTTP(w, r)
	})
}

// guardAdmin puts RequireOwner in front of /admin and /admin/* only, so
// every admin page any node mounts is guarded, whether it exists or not.
func guardAdmin(next http.Handler) http.Handler {
	owner := RequireOwner(next)

	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/admin" || strings.HasPrefix(r.URL.Path, "/admin/") {
			owner.ServeHTTP(w, r)

			return
		}

		next.ServeHTTP(w, r)
	})
}

// csrf refuses, with 403 as net/http's CrossOriginProtection does, a
// request other than GET, HEAD, OPTIONS or TRACE whose authenticity_token
// field or X-CSRF-Token header is not the session's token.
func csrf(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.Method {
		case http.MethodGet, http.MethodHead, http.MethodOptions, http.MethodTrace:
		default:
			sent := r.Header.Get(CSRFHeader) //nolint:canonicalheader // the name as Rails sends it; Get canonicalizes.
			if sent == "" {
				sent = r.PostFormValue(CSRFField)
			}

			if subtle.ConstantTimeCompare([]byte(sent), []byte(CSRFToken(r.Context()))) != 1 {
				http.Error(w, "invalid CSRF token", http.StatusForbidden)

				return
			}
		}

		next.ServeHTTP(w, r)
	})
}
