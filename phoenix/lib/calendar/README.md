# calendar node: Phoenix choices

The node spec (`SPEC.md`) is the law and `rails/packs/calendar/README.md`
holds the readings every build copies (root C16). This file records only
what the Phoenix build had to choose where Rails did not already fix it.

- Public API (the Boundary exports): `Calendex.Calendar.connected?/0`,
  `busy(from, to)` → `{:ok, [{start, end}]}` (UTC `DateTime`s, end
  exclusive), `insert_event(invite)` and `update_event(id, invite)` →
  `{:ok, %Calendex.Calendar.Event{id, meet_url}}`, `delete_event(id)` →
  `:ok`; every Google failure is `{:error, %Calendex.Calendar.Error{}}`
  (an exception struct, so a caller may `raise` it; `reason` keeps the
  transport cause, or `{:status, status}` for a non-2xx answer). A delete
  answered 404 or 410 is `:ok`: the event is gone (.:V6). An insert or
  update reply without an event id is an error, "Google answered no
  event", so the job retries it (.:V6). Not connected: `{:ok, []}`,
  `{:ok, nil}`, `:ok`.
  Callers build `%Calendex.Calendar.Invite{id, summary, start_at, end_at,
  email}`. Tagged tuples replace Rails' raise: the Elixir idiom, and a
  booking POST or an Oban job matches on them directly.
- HTTP client: OTP's `:httpc` (`:inets` in `extra_applications`), no new
  dependency. One deadline of 2000 ms covers each request whole, connect
  and the wait for httpc's profile manager included (.:V5, as Rails' one
  deadline per request since rails calendar B2): `Http.perform/2` runs
  the exchange in a `Task` and shuts it down at the deadline. httpc's
  `timeout` alone does not: its sync caller first asks the profile's
  manager with no timeout, and only then waits `timeout` (B3). httpc's
  `timeout` and `connect_timeout` are still set to 2000 ms, so the
  handler gives the connection up as well. A refresh and its retry are
  separate requests, each with its own 2 s (at most 3 requests, 6 s, per
  call). Plain HTTP only: the bases are localhost (root C3); an `https`
  base would need `:ssl` too.
  Every call goes through the node's own httpc profile
  `:calendex_calendar`, started by `Calendex.Calendar.start_client/0` at
  boot, with `max_keep_alive_length: 0`: an idle keep-alive connection is
  reused, a busy one never takes a second call (calendar:V4). httpc's
  default profile queues up to 5 calls behind one in flight, which put
  a 250-300 ms tail under the slot page (B1). The profile also sets
  `max_sessions: 1_000` (calendar:V5): once that many connections are
  open and busy, httpc sends a call with `connection: close`. At the
  default 2 nearly every call under load dialled anew, and the fake
  Google held ~15,700 sockets in TIME_WAIT at 800/s (B2); now it holds
  almost none. 1000 is far above the calls in flight at any bench step
  (6400/s × 50 ms = 320). Like Go's transport (go calendar V4), idle
  connections stay open until httpc's `keep_alive_timeout` (120 s).
- Settings: `config :calendex, Calendex.Calendar` from config/runtime.exs
  (`GOOGLE_*`, redirect `http://localhost:$PORT/oauth/callback`, PORT
  default 3102), read through `Calendex.Calendar.Settings.get/0`.
  `Settings.override/1` replaces some for the calling process only;
  tests point both bases at their own Bypass, so tests stay `async:
  true`. Every test gets a 60 s timeout, so a stalled machine never
  times a success path out (the real 2 s did, under `hk check --all`);
  only a test that waits a timeout out shortens it to 500 ms, and its
  stub holds the reply until the test releases it, never sleeping
  against the client's clock. `HttpTest` alone runs sync: it suspends
  the profile's manager, and its V4 and V5 tests count what the server
  sees (V4 structurally: all 8 calls held at once; V5 with slack for
  httpc answering before it marks a connection idle). Controller tests
  run the endpoint in the test process, so the override reaches them.
- Encryption (.:V10): `Calendex.Calendar.Encrypted`, an Ecto type over
  `Plug.Crypto.MessageEncryptor` (XChaCha20-Poly1305, what Phoenix's
  encrypted cookies use), key from `Plug.Crypto.KeyGenerator` on the
  endpoint's `secret_key_base` with salt `calendar/refresh_token`, AAD
  `calendar_credentials.refresh_token`. Production derives
  `secret_key_base` from `CALENDEX_SECRET_KEY`, as Rails derives its
  Active Record Encryption keys. No Cloak dependency: Plug's encryptor
  is already in the tree. Ciphertext is not readable across builds
  (neither is Rails'; the bench compares shapes, not values).
- Table: Ecto `timestamps(inserted_at: :created_at, precision: 6)`,
  `text` tokens, `timestamp(6)` columns (B2), the Rails comments. One row
  at most: the unique index `index_calendar_credentials_singleton` on
  `((true))` (no new column, root V12; the other builds may add the same
  index). Store is one upsert onto it (`ON CONFLICT ((true)) DO UPDATE`);
  the earlier delete-all then insert let two stores in flight leave two
  rows, and `current/0` raised on every call after (B4). A token response
  missing `refresh_token`, `access_token` or an integer `expires_in` fails
  the changeset and the old row stays. A refresh whose credential was
  deleted meanwhile (disconnect) is an error, "Google calendar
  disconnected", not a raised `Ecto.StaleEntryError`.
- Authorize URL: query keys sorted, `www-form` encoding (space as `+`),
  as Rails' `to_query`. A blank `login_hint` is dropped, as Rails'
  `presence`.
- Controller: `Calendex.Calendar.ConnectionController` with
  `plug Calendex.Auth.RequireOwner` on every action, the callback
  included. Session key `calendar_oauth_state`; state compared with
  `Plug.Crypto.secure_compare/2`. Disconnect is action `delete`. A
  callback without `code` exchanges `""` (Rails `.to_s`); Google refuses
  it and the owner sees the failure alert.
- Flash keys `:notice` and `:alert`, so the ids are `calendar-notice` and
  `calendar-alert` as in Rails. The 400 page renders the alert directly
  (Rails `flash.now`).
- Text: literal strings in the controller and `~H` template, the copy of
  Rails' `en.yml`. Redirect `Location` is a path; CSRF refusal is Plug's
  403 (auth README).
