# auth node: Phoenix choices

The node spec (`SPEC.md`) is the law and `rails/packs/auth/README.md` holds
the readings every build copies (root C16). This file records only what
the Phoenix build had to choose where Rails did not already fix it.

- Public API (the Boundary exports): `Calendex.Auth.owner?/1` and
  `session_key/0` (`"owner"`); `Calendex.Auth.RequireOwner`, the admin
  guard; `Calendex.Auth.Components.logout_form/1`, the `logout-form`
  every admin page renders.
- Admin guard: an admin controller writes `plug Calendex.Auth.RequireOwner`
  (the Rails base class's `before_action`); an admin LiveView writes
  `on_mount Calendex.Auth.RequireOwner`. The hook redirects with status
  303 (LiveView 1.1 `redirect/2` `:status`), so the first HTTP render of a
  LiveView answers `303 /login` like a controller, and the socket mount
  is refused alike. No router pipeline holds the guard: the router may
  reference nodes, but a guard per page keeps each admin page guarded
  wherever it is mounted.
- Router: Phoenix calls a route's controller from the compiled router,
  so Boundary refused `CalendexWeb.Router` naming
  `Calendex.Auth.SessionController` from inside the web shell, which
  depends on no node (phoenix C2). The router is its own top-level
  boundary with checks off both ways (`check: [in: false, out: false]`);
  it holds routes and pipelines only (§B B1).
- Browser pipeline (router): `fetch_session`, `fetch_live_flash`, the
  root layout (carries `<meta name="csrf-token">`),
  `protect_from_forgery`, `put_secure_browser_headers` with
  `content-security-policy: default-src 'self'` (Sobelow Config.CSP; the
  pages load only same-origin scripts and styles).
- CSRF refusal is Plug's default, `Plug.CSRFProtection.InvalidCSRFTokenError`,
  answered 403 (Rails' default is 422; the reading says "the stack
  default"). Tokens: the form's hidden `_csrf_token`, or the meta value as
  `X-CSRF-Token`.
- Session: Phoenix's signed cookie `_calendex_key` (Rails' is encrypted;
  it holds only the owner flag and the CSRF token either way). Reset on
  login and logout = `configure_session(renew: true)`, `clear_session/1`
  and `delete_csrf_token/0`.
- Redeem is one `UPDATE login_tokens SET used_at … WHERE token_sha256 = ?
  AND used_at IS NULL AND expires_at > now`: the UPDATE holds the row
  lock, so a concurrent second redeem waits and then matches nothing.
  `issue/1` and `redeem/2` take `now` (default `DateTime.utc_now/0`) so
  tests need no clock stub.
- Link base: `CalendexWeb.Endpoint.url/0`, built from endpoint config at
  boot (`http://localhost:$PORT`), never from the request Host.
- Job: `Calendex.Auth.MagicLinkJob`, Oban queue `auth_magic_link` (limit
  3, as Rails' 3 job threads), args `%{"email" => …}` only,
  `max_attempts: 1` (the Rails job has no retry; the owner asks again).
  The owner comparison is `String.trim/1` + `String.downcase/1` on both
  sides. A missing or non-string `email` param enqueues `""`, as Rails'
  `params[:email].to_s`.
- Redirect `Location` is the path (`/login`, `/admin`); Rails sends an
  absolute URL. The contract suite compares paths.
- Text: literal strings in the controller and `~H` templates, no Gettext
  (one locale, as in Rails); the copy is Rails' `en.yml`. The 410 page is
  the login form with notice `login-notice`.
- Table: Ecto `timestamps(inserted_at: :created_at)`; columns are
  `timestamp` (Rails `timestamp(6)`, the same type at PostgreSQL's
  default precision). The unique index keeps Rails' name
  `index_login_tokens_on_token_sha256`.
