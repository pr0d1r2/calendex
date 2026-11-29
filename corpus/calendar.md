# Calendar

The owner connects a Google Calendar (in practice the local fake Google on port 3110) through OAuth. The `state` parameter is random and bound to the session, and the refresh token is stored encrypted with a key derived from `CALENDEX_SECRET_KEY` (root V10). The other nodes then ask the calendar for free/busy and insert, update or delete events. Every call goes to Google uncached, under a 2 s timeout, and an expired access token gets exactly one refresh and one retry (root V5, V10).

## Side by side

| Concern | rails | phoenix | go (chi) | go-fiber |
|---|---|---|---|---|
| Routes | `rails/packs/calendar/config/routes/calendar.rb` | `phoenix/lib/calendex_web/router.ex`, `CalendexWeb.Router` (calendar scope) | `go/internal/calendar/handlers.go`, `(*Calendar).Routes` | same as go, mounted by `go/internal/web/fiberweb/mount.go`, `mount` |
| Connect / callback / disconnect | `rails/packs/calendar/app/controllers/calendar/connections_controller.rb`, `Calendar::ConnectionsController` (`new`, `create`, `destroy`) | `phoenix/lib/calendar/connection_controller.ex`, `Calendex.Calendar.ConnectionController` (`new/2`, `create/2`, `delete/2`) | `go/internal/calendar/handlers.go`: `connect`, `callback`, `disconnect` | same as go |
| Owner guard on the callback | inherits `Auth::AdminController` | `plug Calendex.Auth.RequireOwner` in the controller | `auth.OwnerOnly(c.callback)` in `Routes` (the gate guards only `/admin`) | same as go |
| State generation | `SecureRandom.urlsafe_base64(32)` in `ConnectionsController#new`, kept under `STATE_KEY` in the session | `:crypto.strong_rand_bytes(32)` in `ConnectionController.new/2`, `put_session` | `newState` (`crypto/rand`, 32 bytes) and `auth.SetValue(ctx, StateKey, ...)` | same as go |
| State check | `state_matches?`: `session.delete`, then `ActiveSupport::SecurityUtils.secure_compare` | private `state_matches?/2`: `Plug.Crypto.secure_compare` after `delete_session` | `stateMatches`: `subtle.ConstantTimeCompare` after clearing the value | same as go |
| Authorize URL, code exchange, refresh, revoke | `rails/packs/calendar/app/models/calendar/oauth.rb`, `Calendar::Oauth` (`authorize_url`, `exchange`, `refresh`, `revoke`) | `phoenix/lib/calendar/oauth.ex`, `Calendex.Calendar.Oauth` (same four functions) | `go/internal/calendar/oauth.go`: `authorizeURL`, `exchange`, `refresh`, `revoke`, `grant` | same as go |
| Credential row | `rails/packs/calendar/app/models/calendar/credential.rb`, `Calendar::Credential` (`.current`, `.store!`, `#renew`) | `phoenix/lib/calendar/credential.ex`, `Calendex.Calendar.Credential` (`current/0`, `store/2`, `renew/3`) | `go/internal/calendar/credential.go`: `current`, `store`, `renew`, `forget`; SQL in `go/internal/calendar/queries/calendar_credentials.sql` | same as go |
| Refresh token at rest | `encrypts :refresh_token` (Active Record Encryption); keys set in `rails/packs/calendar/config/initializers/calendar.rb` | custom Ecto type `Calendex.Calendar.Encrypted` in `phoenix/lib/calendar/encrypted.ex` (`Plug.Crypto.MessageEncryptor`, XChaCha20-Poly1305) | `sealer` in `go/internal/calendar/seal.go` (AES-256-GCM, HKDF key), called explicitly by `store`, `renew` and `current` | same as go |
| HTTP client | `rails/packs/calendar/app/models/calendar/http.rb`, `Calendar::Http.perform` / `transmit` (a new `Net::HTTP` per call, from `Calendar::Http.client`) | `phoenix/lib/calendar/http.ex`, `Calendex.Calendar.Http.perform/2` over `:httpc` with its own profile `:calendex_calendar` | `go/internal/calendar/google.go`, `(*Calendar).perform` on the one `*http.Client` from `newClient` in `go/internal/calendar/calendar.go` | same as go: outbound calls use net/http's client, not fasthttp's |
| Timeout (2 s) | `Calendar::Http::TIMEOUT` as one deadline per request: `open_timeout` 2 s, then `Calendar::Http::Deadline` gives every socket read and write only what is left (whole request); `read_timeout` and `write_timeout` 2 s as backstops, `max_retries` 0 | `Calendex.Calendar.Settings` `timeout: 2_000`, passed as httpc `timeout` and `connect_timeout` | `calendar.Timeout` as `http.Client.Timeout` (whole request) | same as go |
| Connection reuse | none: each call opens and closes its own connection | profile options `max_keep_alive_length: 0`: reuse only an idle keep-alive connection, never queue behind a busy one (phoenix calendar V4); `max_sessions: 1_000`: keep every connection opened (V5) | cloned `http.DefaultTransport` with `MaxIdleConnsPerHost = math.MaxInt` (go calendar V4) | same as go |
| Refresh once, then retry | `Calendar::Api#call` / `#refreshed` in `rails/packs/calendar/app/models/calendar/api.rb` | `Calendex.Calendar.Call.request/4` in `phoenix/lib/calendar/call.ex` | `(*api).call` / `refreshed` in `go/internal/calendar/api.go` | same as go |
| Free/busy and events | `Calendar::Api#busy`, `#insert_event`, `#update_event`, `#delete_event`; JSON in `Calendar::Resource` | `Calendex.Calendar.Api` (`busy/2`, `insert_event/1`, ...); JSON in `Calendex.Calendar.Resource` | `(*Calendar).Busy`, `InsertEvent`, `UpdateEvent`, `DeleteEvent` in `go/internal/calendar/calendar.go`; JSON structs in `go/internal/calendar/resource.go` | same as go |
| Failure type | raises `Calendar::Error` (`rails/packs/calendar/app/public/calendar/error.rb`) | returns `{:error, %Calendex.Calendar.Error{}}` (`phoenix/lib/calendar/error.ex`) | returns an error wrapping `calendar.ErrGoogle`, tested with `errors.Is` | same as go |
| Settings from env | `rails/packs/calendar/config/calendar.yml` via `config_for`, read as `Rails.configuration.x.calendar` | `config :calendex, Calendex.Calendar` in `phoenix/config/runtime.exs`, read by `Calendex.Calendar.Settings.get/0` | `calendar.ConfigFromEnv(getenv)` in `go/internal/calendar/config.go` | same as go, with `PORT` defaulted to 3104 by `withPort` (so the redirect URI points at go-fiber) |

## Rails → Phoenix

- `encrypts :refresh_token` → there is no macro, so the build writes a small `Ecto.Type` whose `dump/1` encrypts and `load/1` decrypts. The schema then names that type for the field: `field :refresh_token, Encrypted`.

  ```elixir
    def dump(value) when is_binary(value),
      do: {:ok, MessageEncryptor.encrypt(value, @aad, key(), "")}
  ```

- `Net::HTTP` with a 2 s deadline per request → OTP's built-in `:httpc`, called with charlists and a named profile. The profile is a process started once at boot (`Calendex.Calendar.start_client/0` from `phoenix/lib/calendex/application.ex`).

  ```elixir
    def perform(%Request{} = request, timeout) do
      options = [timeout: timeout, connect_timeout: timeout]
      sent = httpc_request(request)

      request.method
      |> :httpc.request(sent, options, [body_format: :binary], @profile)
      |> reply()
    end
  ```

- `rescue Calendar::Error` → no exceptions for expected failures; results are `{:ok, _}` or `{:error, _}` tuples, chained with `with`.

  ```elixir
      with {:ok, token} <- Oauth.exchange(code),
           {:ok, _credential} <- Credential.store(token) do
        back(conn, :notice, @connected)
      else
        {:error, _reason} -> back(conn, :alert, @failed)
      end
  ```

- `reply.status == 401 ? refreshed(request) : reply` → a `case` on the tagged reply, with pattern matching on the struct field.

  ```elixir
      case attempt(request, credential, settings) do
        {:ok, %Reply{status: 401}} -> refreshed(request, credential, settings)
        {:ok, reply} -> Reply.body(reply)
        {:error, error} -> {:error, error}
      end
  ```

- `secure_compare` with a presence check → two function clauses with guards; anything else falls through to `false`.

  ```elixir
    defp state_matches?(issued, given)
         when is_binary(issued) and issued != "" and is_binary(given) do
      Plug.Crypto.secure_compare(issued, given)
    end

    defp state_matches?(_issued, _given), do: false
  ```

- `Rails.configuration.x.calendar` stubbed in specs → `Calendex.Calendar.Settings.override/1` writes to the process dictionary, so each async test points the client at its own Bypass server without touching global config.

  ```elixir
    def override(settings) do
      Process.put(@override, settings)
      :ok
    end
  ```

## Rails → Go (chi)

Go excerpts are verbatim except that gofmt tabs are shown as four spaces (markdownlint MD010).

- A new `Net::HTTP` per call → one long-lived `*http.Client` per `Calendar`, built at boot. Its transport is tuned so that idle connections are kept (calendar B1).

  ```go
  func newClient() *http.Client {
      transport, _ := http.DefaultTransport.(*http.Transport)
      transport = transport.Clone()
      transport.MaxIdleConns = 0 // no total cap
      transport.MaxIdleConnsPerHost = math.MaxInt

      return &http.Client{Timeout: Timeout, Transport: transport}
  }
  ```

- `encrypts :refresh_token` → no ORM hook. sqlc generates plain parameter structs, so the node calls the sealer itself on write and `open` on read.

  ```go
      err := queries.New(c.db).StoreCredential(ctx, queries.StoreCredentialParams{
          RefreshToken: c.sealer.seal(tok.RefreshToken),
          AccessToken:  tok.AccessToken,
          ExpiresAt:    expiresAt(now, tok),
          Now:          now,
      })
  ```

- Active Record Encryption's key setup → three standard-library calls: HKDF derives a key bound to this one use, then AES and GCM wrap it.

  ```go
      // HKDF-SHA256 fails only for a length over 255 hashes; 32 bytes is one.
      key, _ := hkdf.Key(sha256.New, ikm, nil, sealKeyInfo, sealKeyLength)
      block, _ := aes.NewCipher(key)                 // a 32-byte key is always valid.
      aead, _ := cipher.NewGCMWithRandomNonce(block) // AES's block size is GCM's.
  ```

- `raise` / `rescue` → returned errors. A 401 is a reply, not an error, so the retry check reads both:

  ```go
      rep, err := a.attempt(ctx, method, target, body)
      if err == nil && rep.status == http.StatusUnauthorized {
          rep, err = a.refreshed(ctx, method, target, body)
      }
  ```

- `session.delete(STATE_KEY)` plus `secure_compare` → the auth node's session accessors and `crypto/subtle`.

  ```go
  func stateMatches(req web.Request, sent string) bool {
      issued := auth.Value(req.Context(), StateKey)
      auth.SetValue(req.Context(), StateKey, "")

      return issued != "" && subtle.ConstantTimeCompare([]byte(issued), []byte(sent)) == 1
  }
  ```

- `Calendar.busy(range)` with a Ruby `Range` → explicit `from, to time.Time` and a `context.Context` first argument. The context carries cancellation into the HTTP request (`http.NewRequestWithContext` in `jsonRequest`).

## Rails → go-fiber

- No calendar code is Fiber-specific. The handlers take a `web.Request` and return a `web.Reply`. The Fiber adapter reads query parameters from fasthttp directly:

  ```go
  func (r *request) Query(name string) string {
      return string(r.c.Request().URI().QueryArgs().Peek(name))
  }
  ```

- The route table entry that guards the callback is the one the chi build uses; calendar V5 requires it to behave the same on both stacks:

  ```go
          {Method: http.MethodGet, Path: "/oauth/callback", Handle: auth.OwnerOnly(c.callback)},
  ```

- The calendar steps of `script` in `go/cmd/calendex-fiber/main_test.go` (connect, a forged state, a missing state, disconnect) are played against chi and Fiber by `TestChiAndFiberAnswerEveryStepAlike`, which compares the two answers.
- Choosing Fiber does not change the outbound client. Calls to Google still go through `net/http`, so calendar B1's transport tuning applies unchanged.

## What differs and why

- **Three opposite fixes for connection handling.** The same load (the bench's slot page at a fixed rate against a fake Google adding 50 ms) broke two builds in opposite ways:
  - Go calendar B1: `http.DefaultTransport` keeps only 2 idle connections per host, so under concurrency nearly every call dialled a new one. The closed sockets sat in TIME_WAIT until the machine ran out of ephemeral ports. The fix keeps every idle connection (`MaxIdleConnsPerHost = math.MaxInt`), and V4 is tested by `TestPerformReusesConnectionsUnderConcurrentCalls` in `go/internal/calendar/google_test.go` (4 waves of 32 calls, at most 32 dials).
  - Phoenix calendar B1: httpc's default profile reuses a busy keep-alive connection by queueing up to 5 calls behind it, so slot-page p95 reached 268 ms. The fix sets `max_keep_alive_length: 0`: never queue, and open a new connection instead. V4 is tested by "never queues a call behind another in flight (calendar:V4)" in `phoenix/test/calendar/http_test.exs`: 8 concurrent calls must all reach a server that holds every reply until all 8 arrived (a timed version, 8 calls of 150 ms in under 300 ms, flaked on a loaded machine until wave 28).
  - Phoenix calendar B2: the B1 fix left httpc's `max_sessions` at 2. Past 2 open, busy connections httpc sends a call with `connection: close`, so under load nearly every call dialled anew and the fake Google held ~15,700 sockets in TIME_WAIT at 800/s (bench 2026-11-29). The fix raises `max_sessions` to 1000, and V5 is tested by "reuses its connections under concurrent calls (calendar:V5)" in `phoenix/test/calendar/http_test.exs` (waves of 8, 32, 32 and 32 calls, at most 48 dials: httpc answers a call before it marks the connection idle, so a loaded machine dials a few more than 32; the default profile's 80 still fails). The first wave is smaller on purpose: a test whose waves all have the same size finds an idle connection for every call and passes either way.
  - Rails has no such row: `Calendar::Http.transmit` calls `start` with a block, which opens and closes a connection per call, so it never reuses and never queues. It pays a TCP handshake per call instead.

  Lesson: "connection reuse" is two settings, how many connections to keep and whether to queue on a busy one, and each runtime's default gets a different one wrong for this workload. Phoenix needed both. Tests that make one call at a time cannot see either bug, and tests whose concurrency never rises cannot see the first.
- **Rails calendar B1: a test library hid a missing `require`.** `Calendar::Http` used `Net::HTTP` without `require 'net/http'`. WebMock loads it in specs, so every spec passed, and the first real call to fake Google raised `NameError`; only a smoke run caught it. The fix added the require, and invariant V4 says the client must not need test gems, checked by `rails/packs/calendar/integration/calendar_spec.rb` against the running fake Google. Phoenix (OTP's `:httpc`, started explicitly) and Go (`net/http`, imported explicitly) cannot fail this way.
- **What "2 s timeout" means.** Go's `http.Client.Timeout` bounds the whole request. Phoenix runs each request in a `Task` shut down at one 2 s deadline (phoenix calendar B3): httpc's own `timeout` starts only once its profile manager took the request, and the caller waits on that manager with no timeout. Rails used to set open, write and read timeouts separately, each 2 s, so a server that sent a header line every 0.4 s held a call 3.26 s, and it answered (rails calendar B2). Now Rails keeps one deadline per request: `Calendar::Http::Connect` hooks `on_connect`, and `Calendar::Http::Deadline` resets the socket's read and write timeouts to what is left before every wait, so the same server fails the call at 2.01 s. `Net::HTTP` has no whole-request timeout, and `Timeout.timeout` would interrupt the thread from outside; `Net::HTTP` itself still wraps the TCP open in it, which `open_timeout` bounds. Since 2026-11-29 `max_retries` is 0: Net::HTTP's default of 1 sent a timed-out DELETE again on a second connection (rails calendar B3). All three give the refresh and the retry their own fresh timeout.
- **Refresh is reactive everywhere.** All three store `expires_at` but never read it; a 401 triggers the refresh. That costs one wasted request per expiry but never acts on a clock that disagrees with Google's.
- **Encryption mechanism.** Each build uses its stack's standard mechanism (root V10): Active Record Encryption (AES-256-GCM, keys from `secret_key_base` through `key_generator`), Plug's `MessageEncryptor` (XChaCha20-Poly1305, key from `secret_key_base` through `Plug.Crypto.KeyGenerator`), and Go's standard library (AES-256-GCM, key from HKDF-SHA256). Phoenix and Go both bind the ciphertext to its column with associated data (`calendar_credentials.refresh_token`), so a value copied into another column fails to decrypt.
- **Encryption is implicit or explicit.** In Rails and Phoenix the model or type does it, so no code path can store plaintext by accident. In Go every query site must call `seal` and `open`; `TestStoreKeepsTheRefreshTokenEncrypted` in `go/internal/calendar/credential_test.go` guards the one write path.
- **Go without `CALENDEX_SECRET_KEY`.** The sealer then uses a random per-process key. A restarted process cannot open the stored refresh token, so `current` returns a key error. That error deliberately does not wrap `ErrGoogle` (`TestEveryCallReportsACredentialItCannotRead` in `go/internal/calendar/calendar_test.go` pins it), so the booking node does not treat it as "Google is down". The slot page errors instead of quietly showing slots without busy times, until the owner disconnects (which forgets an unreadable credential) and connects again. Rails, Phoenix and, since go B1, Go refuse to boot in production without the variable (see `corpus/tokens-and-secrets.md`), but a changed key would break their stored credential the same way.
- **Disconnect is best effort in all three.** A failed revoke never keeps the owner connected. The fake Google's own fixtures B2 (`/revoke` answered before reading the body, so a client could see a reset instead of a 200) showed why: a flaky revoke must not block forgetting the tokens.

## Exercises

1. **Phoenix: let idle connections go sooner.** The profile in `phoenix/lib/calendar/http.ex` keeps an idle connection for httpc's default `keep_alive_timeout`, 120 s. Add `keep_alive_timeout` to `@profile_options`, and next to "reuses its connections under concurrent calls (calendar:V5)" in `phoenix/test/calendar/http_test.exs` add a test that a call made after that timeout dials a new connection (count client ports, as that test does). Then decide what a calendar node that is idle most of the day should hold open.
2. **Go: refresh before the call when `expires_at` has passed.** Read `expires_at` in `current` (`go/internal/calendar/credential.go`, plus the query in `go/internal/calendar/queries/calendar_credentials.sql` and `sqlc generate`), and refresh in `(*api).call` before the first attempt. Next to `TestAnExpiredTokenIsRefreshedOnceAndTheCallRetried` in `go/internal/calendar/api_test.go`, add a test that the fake server sees no 401 at all. Keep `TestASecond401IsErrGoogleWithoutAnotherRefresh` green.
3. **go-fiber: put a calendar refusal into the parity script.** Add a step to `script` in `go/cmd/calendex-fiber/main_test.go`: GET `/oauth/callback?state=x&code=y` after `/logout`, which should be 303 `/login` on both stacks. `TestChiAndFiberAnswerEveryStepAlike` proves the Fiber adapter keeps calendar V5.
4. **Phoenix: make the timeout a whole-request budget across the retry.** Today the refresh and the retry each get 2 s. Change `Calendex.Calendar.Call.request/4` in `phoenix/lib/calendar/call.ex` to pass the remaining budget instead. The existing test "gives the retry its own timeout" in `phoenix/test/calendar/call_test.exs` then fails, which is the point: rewrite it to pin the new rule, and note which root invariant (V5) the change still satisfies.
