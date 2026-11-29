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

// Gate is the session, CSRF and admin guard every request passes before
// routing, on either web stack (auth:V3). In order: the cookie's session
// (or a new one) goes on the context; a state change from another origin
// (net/http's CrossOriginProtection) or whose token does not match is
// refused with 403 (.:V11); /admin and /admin/* without the owner's
// session get 303 /login (auth:V2). The pass's cookie is the session's,
// once anything in it changed.
func (a *Auth) Gate(req web.Request) web.Pass {
	s := a.codec.load(req.Cookie(CookieName), a.now())
	ctx := web.WithCSRFToken(context.WithValue(req.Context(), sessionKey{}, s), s.CSRF)
	pass := web.Pass{Context: ctx, Cookie: func() string {
		if !s.dirty {
			return ""
		}

		return a.codec.cookie(s).String()
	}}

	if refusal, refused := a.refuse(req, s); refused {
		pass.Refusal = &refusal
	}

	return pass
}

// refuse is the answer for a request the gate stops, false for one it
// lets through.
func (a *Auth) refuse(req web.Request, s *session) (web.Reply, bool) {
	err := a.crossOrigin(req)
	if err != nil {
		return web.Error(http.StatusForbidden, err.Error()), true
	}

	switch req.Method() {
	case http.MethodGet, http.MethodHead, http.MethodOptions, http.MethodTrace:
	default:
		sent := req.Header(CSRFHeader)
		if sent == "" {
			sent = req.PostFormValue(CSRFField)
		}

		if subtle.ConstantTimeCompare([]byte(sent), []byte(s.CSRF)) != 1 {
			return web.Error(http.StatusForbidden, "invalid CSRF token"), true
		}
	}

	if guarded(req.Path()) && !s.Owner {
		return web.Redirect(http.StatusSeeOther, "/login"), true
	}

	return web.Reply{}, false
}

// crossOrigin is net/http's CrossOriginProtection verdict on req, which
// reads only its method, Host and the Sec-Fetch-Site and Origin headers;
// a safe method passes without the probe being built.
func (a *Auth) crossOrigin(req web.Request) error {
	switch req.Method() {
	case http.MethodGet, http.MethodHead, http.MethodOptions:
		return nil
	}

	//nolint:wrapcheck // the check's own text is the 403 body, as its Handler writes it.
	return a.origins.Check(&http.Request{Method: req.Method(), Host: req.Host(), Header: http.Header{
		"Sec-Fetch-Site": {req.Header("Sec-Fetch-Site")},
		"Origin":         {req.Header("Origin")},
	}})
}

// guarded reports whether path is /admin or under /admin/, which the
// gate guards whether a node mounts it or not.
func guarded(path string) bool { return path == "/admin" || strings.HasPrefix(path, "/admin/") }

// Middleware is Gate for chi: cmd/calendex mounts it on the whole router,
// and the session cookie goes out with the response's header.
func (a *Auth) Middleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		pass := a.Gate(web.NetRequest(r))
		r = r.WithContext(pass.Context) //nolint:contextcheck // the gate's context derives from r's.
		out := &sessionWriter{ResponseWriter: w, cookie: pass.Cookie}

		if pass.Refusal != nil {
			var w http.ResponseWriter = out
			web.Write(w, r, *pass.Refusal)
		} else {
			next.ServeHTTP(out, r)
		}

		if !out.written {
			out.WriteHeader(http.StatusOK)
		}
	})
}

// OwnerOnly sends a request without the owner's session to /login with
// 303 before h runs (auth:V2, .:V11). Gate applies the same to /admin
// and /admin/*; a node wraps any other owner-only route in it.
func OwnerOnly(h web.Handler) web.Handler {
	return func(req web.Request) web.Reply {
		if !Owner(req.Context()) {
			return web.Redirect(http.StatusSeeOther, "/login")
		}

		return h(req)
	}
}
