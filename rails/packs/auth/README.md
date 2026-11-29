# auth pack: choices the other builds copy

The node spec (`SPEC.md`) is the law; these are the readings the Rails build
chose where it was silent.

- POST `/login` answers `303 /login` with one notice, whatever the email.
- POST `/login` enqueues a job for every address; only the job compares the
  address with the owner's (trimmed, case-insensitive), issues the token
  and sends the mail. Request timing never reveals the owner address, and
  the raw token never sits in the job table.
- The link is `http://localhost:$PORT/login/:token`, from config at boot,
  never from the request Host header. The token never reaches the log:
  `/login/` is in `config.filter_redirect`, and `CalendexFilteredPath`
  (app shell) logs such a request path as `[FILTERED]` (root V9).
- A used, expired or unknown token answers `410` with the login form and a
  notice. Valid while `expires_at > now`: expired at exactly 15 minutes.
  Redeem takes a row lock, so two concurrent redeems cannot both win.
- Session: the stack's signed cookie holding only the sign-in time (Unix
  seconds, key `owner`); no session table. The server checks it on every
  admin request: the session expires 14 days after sign-in, exactly at 14
  days (root V11); a cookie without a sign-in time is no owner session.
  Login and logout both reset the session; POST `/logout` answers `303
  /login` with or without a session.
- CSRF refusal answers `403` in every build (root V11, B1); Rails maps
  `InvalidAuthenticityToken` to it in `config/initializers/auth.rb`,
  where its default is 422. The `<meta
  name="csrf-token">` value sent as `X-CSRF-Token` must be accepted.
- Element ids: `login-form`, field `email`, `logout-form` (on every admin
  page).
- Table `login_tokens`: the spec columns plus `id`, `created_at`,
  `updated_at` (root V12).
