# auth node (Go): choices Rails did not fix

The node spec (`SPEC.md`) is the law and `rails/packs/auth/README.md` the
binding readings (root C16). These are the choices the Go stack made where
neither said, and the one place it reads Rails differently.

- API: `auth.New(auth.ConfigFromEnv(os.Getenv), pool, mailer)`;
  `AddWorkers(workers)` registers the magic-link worker (queue and kind
  `auth_magic_link`, the Rails job's queue name); `Middleware` goes on the
  whole router and `Routes(jobs)` mounts `/login`, `/login/{token}` and
  `/logout`. `cmd/calendex` wires all of it, and starts River, which no
  node did before. The shell (`internal/web`) names no node: `web.Deps`
  carries `Middleware` and `Routes` from `cmd/calendex`.
- For other nodes: `Owner(ctx)`, `CSRFToken(ctx)`, `Flash(ctx, kind)` /
  `SetFlash(ctx, kind, msg)` (a Rails flash: shown on the next request
  only), `Value` / `SetValue` (for the OAuth state, root V10),
  `OwnerOnly` for an owner-only route outside `/admin`, and the templ
  components `CSRFInput()` (in every state-changing form) and
  `LogoutForm()` (on every admin page). Session changes must happen before
  the response is written: the cookie goes out with the header.
- Admin guard: `Middleware` itself sends `/admin` and every `/admin/*`
  path without the owner's session to `303 /login`, so no node can forget
  it. An unknown `/admin/...` path is therefore 303 without a session, not
  Rails' 404; with the session it is 404 as in Rails.
- Session: Go has no stack cookie session, so it is a hand-written signed
  cookie, `_calendex_session`: base64url(JSON) `.` HMAC-SHA256, HttpOnly,
  SameSite=Lax, path `/`, ended with the browser, `Secure` only with
  `CALENDEX_ENV=production` (locally the build serves plain http). It
  holds the owner flag, the sign-in time (`iat`, Unix seconds), the CSRF
  token, the flash and node values, as Rails' session does; signed, not
  encrypted (as Phoenix's default). A cookie that does not verify is a
  new session, and so is an owner session signed in `SessionAge` (14 days,
  root V11) or more ago, or one without `iat`: the gate checks the signed
  time, so a browser that keeps the cookie gains nothing.
- Key: HKDF-SHA256 of `CALENDEX_SECRET_KEY` (`DeriveKey`, which calendar
  and booking call too, each with its own info string); when it is unset
  the key is random per process, so sessions end on restart (Rails reads a
  dev secret file instead). With `CALENDEX_ENV=production`, `internal/app`
  refuses to start without the secret, as Rails and Phoenix do in
  production, or with one under 32 bytes; a `CALENDEX_ENV` other than
  `development`, `test`, `production` or unset stops the boot too, so a
  typo never runs production as development.
- CSRF: synchronizer token as Rails: 128 random bits per session, sent
  back as the `authenticity_token` form field (Rails' name) or the
  `X-CSRF-Token` header, which the layout's `<meta name="csrf-token">`
  carries. Every method but GET, HEAD, OPTIONS and TRACE is checked, on
  every route. net/http's `CrossOriginProtection` runs first, so a
  cross-site browser POST is refused even with a token. **Refusal is 403**,
  the Go standard library's (`CrossOriginProtection`), where Rails' stack
  default is 422; the reading says "the stack default", the contract wants
  a 4xx.
- Token: 32 random bytes, unpadded base64url (43 characters), as Rails'
  `SecureRandom.urlsafe_base64(32)`. Redeem is one `UPDATE ... WHERE
  used_at IS NULL AND expires_at > now`: PostgreSQL's row lock makes a
  concurrent second redeem re-check and match nothing, one query where
  Rails takes a lock, a select and an update.
- Times: `login_tokens` copies Rails' columns exactly, `timestamp(6)
  without time zone` holding UTC; sqlc maps it to `time.Time` and auth
  always writes `.UTC()`, since pgx writes the wall clock as is.
- Owner match: `strings.EqualFold` after `TrimSpace`, Unicode case folding
  where Rails' `casecmp?` folds ASCII only; no address differs on that.
- A mail failure fails the job, so River retries it; the unused token is
  left to expire, as in Rails.
- Page text is the Rails locale's, as constants: Go has no i18n here.
