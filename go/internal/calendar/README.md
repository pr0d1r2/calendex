# calendar node (Go): choices Rails did not fix

The node spec (`SPEC.md`) is the law and `rails/packs/calendar/README.md`
the binding readings (root C16). These are the choices the Go stack made
where neither said, and the places it reads Rails differently.

- API: `calendar.New(calendar.ConfigFromEnv(os.Getenv), pool)`;
  `Routes()` mounts `GET /admin/calendar`, `GET /admin/calendar/connect`,
  `POST /admin/calendar/disconnect` and `GET /oauth/callback`, the last
  wrapped in `auth.OwnerOnly` (auth's `Middleware` already guards
  `/admin/*` and checks CSRF). No jobs, so no `AddWorkers`. `cmd/calendex`
  builds it on the pool and mounts it after auth.
- For other nodes (booking): `Connected(ctx)`, `Busy(ctx, from, to)` →
  `[]Interval{Start, End}` (UTC, end exclusive), `InsertEvent(ctx,
  Invite)` and `UpdateEvent(ctx, id, Invite)` → `*Event{ID, MeetURL}`,
  `DeleteEvent(ctx, id)`, `Invite{ID int64, Summary, StartAt, EndAt,
  Email}`. Not connected: `Busy` is `nil, nil`, the event calls are `nil,
  nil` / `nil` and ask Google nothing, as Rails.
- Errors: every Google failure wraps the sentinel `ErrGoogle` (Rails'
  `Calendar::Error`), with the Rails messages after it: `Google
  unreachable`, `Google answered 500`, `Google answered no JSON`. A token
  response without an access or refresh token, an answer of another
  JSON shape and an inserted event without an id are `ErrGoogle` too, and
  so is a stored refresh token that does not open with this key (root V6,
  calendar:V6): the slot page shows its notice, a booking POST answers
  503 and the notice job confirms without a Meet link, never a 500. A
  database error is a plain error, not `ErrGoogle`.
- Delete: a 404 or 410 means Google no longer has the event, which is
  what the delete wanted, so it answers nil (root V6, calendar:V6).
- Timeout: `http.Client.Timeout` of 2 s per request covers connect,
  write and read together, as Rails' one deadline does since rails
  calendar B2; a refresh
  and its retry are separate requests, each with its own 2 s.
- Connections (calendar:V4): `New` builds one `http.Client` for every
  call, API and OAuth, on a clone of `http.DefaultTransport` with no idle
  cap (`MaxIdleConns` 0, `MaxIdleConnsPerHost` `math.MaxInt`): the pool
  grows to the peak of concurrent calls and idle connections close after
  the default 90 s. The default 2 per host dialled nearly every call under
  load and filled the ephemeral ports with TIME_WAIT (B1). No root C8
  size bounds the peak (the server caps no in-flight requests, a call
  holds no DB connection), so the pool is not sized to `GOMAXPROCS`.
- Encryption (.:V10): the refresh token is sealed with AES-256-GCM from
  the standard library (`crypto/cipher.NewGCMWithRandomNonce`), Go's
  standard mechanism where Rails has Active Record Encryption. The key is
  HKDF-SHA256 of `CALENDEX_SECRET_KEY` with the info `calendex calendar
  refresh token`, so the secret that also keys auth's cookie encrypts
  nothing itself; the column name is the additional data. Stored as
  unpadded base64url of nonce, ciphertext and tag. Without the secret the
  key is random per process, as auth's: a credential stored by an earlier
  process does not open, the calls answer `ErrGoogle` and the owner
  connects again (disconnect still deletes it, without a revoke).
- The `refresh_token` column comment is the Rails one, word for word
  ("Active Record Encryption ciphertext ..."), though the Go ciphertext is
  AES-GCM: root V12 compares schemas, comments included.
- Storing: one statement, `WITH gone AS (DELETE ...) INSERT ...`, where
  Rails takes a transaction; a refresh is one `UPDATE` keeping the stored
  refresh token through `COALESCE` when Google sends none.
- Migration `00006`: goose numbers in Rails' order, leaving `00003`-`00005`
  for availability's three tables, built in the same wave.
- The OAuth state is a session value through `auth.SetValue` under the
  Rails key `calendar_oauth_state`; "used up" is setting it to the empty
  string, which never matches.
- Event ids are escaped as `ERB::Util.url_encode` does (all but
  `A-Z a-z 0-9 - _ . ~`), not with Go's looser `url.PathEscape`.
- A callback whose exchange works but whose store hits a database error
  answers 500, as an unrescued error in Rails would.
- Page text is the Rails locale's, as constants: Go has no i18n here.
  The disconnect button is a plain form with `auth.CSRFInput()`, Rails'
  `button_to`; the connect link has no `data-turbo` (no Turbo here).
- Smoke: two tests talk to the real fake Google on `GOOGLE_API_BASE` /
  `GOOGLE_OAUTH_BASE` (default `localhost:3110`): the client end to end
  with the expired code, and the whole connect through the fake's
  authorize redirect (Rails calendar B1). They fail, not skip, when it
  is down, as the database tests do without PostgreSQL.
