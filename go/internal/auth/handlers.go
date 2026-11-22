package auth

import (
	"bytes"
	"net/http"

	"github.com/a-h/templ"
	"github.com/go-chi/chi/v5"
)

// The page text, the Rails locale's words (rails auth config/locales).
const (
	noticeKind = "notice"
	sentNotice = "If that is the owner's address, a sign-in link is on its way. " +
		"It works once, within 15 minutes."
	goneNotice = "That sign-in link is used, expired or unknown. Ask for a new one."
)

// Routes mounts root §I GET | POST /login, GET /login/:token and POST
// /logout; POST /login enqueues the magic-link job through jobs.
func (a *Auth) Routes(jobs Jobs) func(chi.Router) {
	return func(router chi.Router) {
		router.Get("/login", a.loginForm)
		router.Post("/login", a.askForLink(jobs))
		router.Get("/login/{token}", a.redeemLink)
		router.Post("/logout", a.logout)
	}
}

// loginForm is GET /login: the email form, with the flash notice if any.
func (*Auth) loginForm(w http.ResponseWriter, r *http.Request) {
	//nolint:contextcheck // a templ component takes its context at Render, inside render.
	render(w, r, http.StatusOK, LoginPage(Flash(r.Context(), noticeKind)))
}

// askForLink is POST /login: one answer for every address, 303 /login
// with the sent notice; the job alone decides whether a link goes out.
func (*Auth) askForLink(jobs Jobs) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		_, err := jobs.Insert(r.Context(), MagicLinkArgs{Email: r.PostFormValue("email")}, nil)
		if err != nil {
			http.Error(w, "could not queue the sign-in link", http.StatusInternalServerError)

			return
		}

		SetFlash(r.Context(), noticeKind, sentNotice)
		http.Redirect(w, r, "/login", http.StatusSeeOther)
	}
}

// redeemLink is GET /login/:token: a fresh owner session and 303 /admin,
// once per link; a used, expired or unknown one is 410 with the form.
func (a *Auth) redeemLink(w http.ResponseWriter, r *http.Request) {
	ok, err := redeem(r.Context(), a.db, chi.URLParam(r, "token"), a.now())
	if err != nil {
		http.Error(w, "could not check the sign-in link", http.StatusInternalServerError)

		return
	}

	if !ok {
		//nolint:contextcheck // a templ component takes its context at Render, inside render.
		render(w, r, http.StatusGone, LoginPage(goneNotice))

		return
	}

	s := current(r.Context())
	s.reset()
	s.Owner = true

	http.Redirect(w, r, "/admin", http.StatusSeeOther)
}

// logout is POST /logout: the session ends, whoever held it (CSRF-checked
// by Middleware, .:V11), and 303 /login.
func (*Auth) logout(w http.ResponseWriter, r *http.Request) {
	current(r.Context()).reset()
	http.Redirect(w, r, "/login", http.StatusSeeOther)
}

// render writes page with status, rendered in full first so a failed
// render is a 500, not half a page.
func render(w http.ResponseWriter, r *http.Request, status int, page templ.Component) {
	var body bytes.Buffer

	err := page.Render(r.Context(), &body)
	if err != nil {
		http.Error(w, "could not render the page", http.StatusInternalServerError)

		return
	}

	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	w.WriteHeader(status)
	_, _ = w.Write(body.Bytes())
}
