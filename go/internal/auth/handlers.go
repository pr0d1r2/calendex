package auth

import (
	"calendex/internal/web"
	"net/http"

	"github.com/a-h/templ"
)

// The page text, the Rails locale's words (rails auth config/locales).
const (
	noticeKind = "notice"
	sentNotice = "If that is the owner's address, a sign-in link is on its way. " +
		"It works once, within 15 minutes."
	goneNotice = "That sign-in link is used, expired or unknown. Ask for a new one."
)

// Routes is root §I GET | POST /login, GET /login/:token and POST
// /logout; POST /login enqueues the magic-link job through jobs.
func (a *Auth) Routes(jobs Jobs) web.Table {
	return web.Table{Routes: []web.Route{
		{Method: http.MethodGet, Path: "/login", Handle: a.loginForm},
		{Method: http.MethodPost, Path: "/login", Handle: askForLink(jobs)},
		{Method: http.MethodGet, Path: "/login/{token}", Handle: a.redeemLink},
		{Method: http.MethodPost, Path: "/logout", Handle: logout},
	}}
}

// loginForm is GET /login: the email form, with the flash notice if any.
func (*Auth) loginForm(req web.Request) web.Reply {
	return page(http.StatusOK, LoginPage(Flash(req.Context(), noticeKind)))
}

// askForLink is POST /login: one answer for every address, 303 /login
// with the sent notice; the job alone decides whether a link goes out.
func askForLink(jobs Jobs) web.Handler {
	return func(req web.Request) web.Reply {
		_, err := jobs.Insert(req.Context(), MagicLinkArgs{Email: req.PostFormValue("email")}, nil)
		if err != nil {
			return web.Error(http.StatusInternalServerError, "could not queue the sign-in link")
		}

		SetFlash(req.Context(), noticeKind, sentNotice)

		return web.Redirect(http.StatusSeeOther, "/login")
	}
}

// redeemLink is GET /login/:token: a fresh owner session and 303 /admin,
// once per link; a used, expired or unknown one is 410 with the form.
func (a *Auth) redeemLink(req web.Request) web.Reply {
	ok, err := redeem(req.Context(), a.db, req.Param("token"), a.now())
	if err != nil {
		return web.Error(http.StatusInternalServerError, "could not check the sign-in link")
	}

	if !ok {
		return page(http.StatusGone, LoginPage(goneNotice))
	}

	s := current(req.Context())
	s.reset()
	s.Owner = true
	s.SignedIn = a.now().Unix()

	return web.Redirect(http.StatusSeeOther, "/admin")
}

// logout is POST /logout: the session ends, whoever held it (CSRF-checked
// by Gate, .:V11), and 303 /login.
func logout(req web.Request) web.Reply {
	current(req.Context()).reset()

	return web.Redirect(http.StatusSeeOther, "/login")
}

// page is the page with status; a failed render is a 500.
func page(status int, component templ.Component) web.Reply {
	return web.Page(status, component, "could not render the page")
}
