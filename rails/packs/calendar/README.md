# calendar pack: choices the other builds copy

The node spec (`SPEC.md`) is the law; these are the readings the Rails build
chose where it was silent. Phoenix and Go copy them so the three builds
talk to the fake Google, and show the owner the calendar page, alike.

## Pages

- `GET /admin/calendar`: `#calendar-status` (`data-connected="true|false"`),
  then the connect link `#calendar-connect` when disconnected or the form
  `#calendar-disconnect-form` when connected, then `#logout-form`. Flash
  messages show as `#calendar-notice` or `#calendar-alert`.
- `GET /admin/calendar/connect` answers `302` to
  `$GOOGLE_OAUTH_BASE/o/oauth2/v2/auth` with `client_id`, `redirect_uri`,
  `response_type=code`, `scope` (calendar.events and calendar.freebusy),
  `access_type=offline`, `prompt=consent` and `state`. A `login_hint` query
  parameter is passed on; `login_hint=expired` makes the fake Google issue
  the access token `expired`, for trying the refresh.
- `state` is 256 random bits (urlsafe base64), kept in the session and used
  up by the first callback, matching or not; compared in constant time.
- `GET /oauth/callback` sits behind the owner session like every
  `/admin/*` page: without it, `303 /login`. Missing or other state:
  `400` with the calendar page and an alert; the code is never exchanged.
  Matching state: exchange, store, `303 /admin/calendar`. A refused
  exchange, or a token response without a `refresh_token`: nothing stored,
  `303 /admin/calendar` with an alert.
- Disconnect is `POST /admin/calendar/disconnect` (CSRF-checked), `303
  /admin/calendar`. It revokes the refresh token at `$GOOGLE_OAUTH_BASE/revoke`
  when it can and deletes the row whatever Google answers.
- The redirect URI is `http://localhost:$PORT/oauth/callback`, from config
  at boot, never from the request Host header.

## Storage

- Table `calendar_credentials`: `refresh_token`, `access_token`,
  `expires_at`, plus `id`, `created_at`, `updated_at` (root V12). At most one
  row; connecting again replaces it.
- Only `refresh_token` is encrypted (the spec's column); the access token
  lives an hour. Rails: Active Record Encryption, keys derived from
  `secret_key_base` = `CALENDEX_SECRET_KEY`.
- A refresh keeps the stored refresh token unless the response carries a
  new one (the fake one does, real Google usually does not).

## Client

- Bases: `GOOGLE_API_BASE` + `/calendar/v3/...`, `GOOGLE_OAUTH_BASE` +
  `/o/oauth2/v2/auth`, `/token`, `/revoke`. Defaults: both
  `http://localhost:3110`; `GOOGLE_CLIENT_ID` `calendex-local`,
  `GOOGLE_CLIENT_SECRET` `calendex-local-secret`.
- Timeout 2 s per HTTP request, connect included (root V5): one deadline
  2 s after the request starts. Connect waits at most `open_timeout` 2 s
  (`Net::HTTP` itself wraps the TCP open in `Timeout.timeout`); every
  write and read after it waits only what is left of the deadline
  (`Calendar::Http::Deadline` on the socket). `read_timeout` and
  `write_timeout` 2 s back it up for a wait that `rbuf_fill` or `writing`
  does not re-arm. Separate 2 s open, write and read timeouts let a server
  that sends a header line every 0.4 s hold a call 3.26 s and answer; now
  it fails at 2.01 s (B2). A spec asserts the overridden private
  net-protocol and net-http methods still exist. A refresh and its retry
  are separate requests, each with its own 2 s, so a call with a 401
  makes at most 3 requests (root V5).
- Nothing is resent: `max_retries` 0. Net::HTTP's default 1 sent a timed-out
  DELETE again on a second connection (B3).
- The refresh is reactive: any `401` gets one refresh grant, then one
  retry; a second `401` is an error. `expires_at` is stored, not consulted.
- Errors: unreachable, timeout, a body that is not a JSON object, any
  non-2xx status, a refused refresh, or a malformed reply (a busy time not
  ISO 8601, an event without a string id, a token without `access_token`
  or a numeric `expires_in`, B4). Rails raises `Calendar::Error`.
- Delete answered `404` or `410`: the event is gone, which is what delete
  wanted; done, no error (root V6).
- Not connected is not an error: busy is empty and insert, update and
  delete do nothing, asking Google nothing.
- freeBusy asks `items: [{id: "primary"}]` with `timeMin`/`timeMax` in UTC
  and reads `calendars.primary.busy`, absent meaning none.
- Insert: `POST .../calendars/primary/events?conferenceDataVersion=1` with
  `summary`, `start.dateTime`, `end.dateTime` (UTC), `attendees` = the
  booker, and `conferenceData.createRequest` (`requestId` = booking id,
  `hangoutsMeet`). The Meet link is `hangoutLink`. Update is a PATCH of the
  same fields without `conferenceData`; delete expects `204` (`404` and
  `410` count as done). Event ids are URL-escaped in the path.

## Public API (Rails)

`Calendar.connected?`, `Calendar.busy(range)` → Array of UTC `Time`
ranges (end exclusive), `Calendar.insert_event(invite)` and
`Calendar.update_event(id, invite)` → `Calendar::Event(id, meet_url)` or
nil, `Calendar.delete_event(id)` → nil, `Calendar::Invite(id, summary,
start_at, end_at, email)`, `Calendar::Error`. Callers own the summary: the
fake Google fails any insert whose summary holds `[fail]`.
