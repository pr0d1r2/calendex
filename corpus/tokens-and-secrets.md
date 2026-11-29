# Tokens and secrets

Every token a URL carries is at least 128 random bits, and the database keeps only its SHA-256 (root V9). That covers the magic link that signs the owner in and the booking token in `/b/:token`, which stays valid until the booking starts and then answers 410. One environment secret, `CALENDEX_SECRET_KEY`, keys everything that must be signed or encrypted: the session cookie, the refresh token at rest (root V10) and the raw booking token while it waits in a job. This file also covers how each build reads the root §I env variables.

## Side by side

| Concern | rails | phoenix | go (chi) | go-fiber |
|---|---|---|---|---|
| Random token (magic link) | `SecureRandom.urlsafe_base64(32)` in `Auth::LoginToken.issue` (`rails/packs/auth/app/models/auth/login_token.rb`) | `:crypto.strong_rand_bytes(32)` + `Base.url_encode64(padding: false)` in `Calendex.Auth.LoginToken.issue/1` | `newToken` in `go/internal/auth/token.go` (`crypto/rand`, `base64.RawURLEncoding`) | same as go |
| Random token (booking) | `Booking::Token.generate` in `rails/packs/booking/app/models/booking/token.rb` | `Calendex.Booking.Token.generate/0` in `phoenix/lib/booking/token.ex` | `newToken` in `go/internal/booking/token.go` (a second copy, one per node) | same as go |
| Token strength | 32 bytes = 256 bits, 43 URL-safe characters, in every build (V9 asks for at least 128) | same | same | same |
| Stored form | `Digest::SHA256.hexdigest` (`Auth::LoginToken.digest`, `Booking::Token.digest`), column `token_sha256`, validated `length: { is: 64 }` | `:crypto.hash(:sha256, _)` + `Base.encode16(case: :lower)` (`digest/1` in both modules) | `sha256.Sum256` + `hex.EncodeToString` (`digest` in `go/internal/auth/token.go` and `go/internal/booking/token.go`) | same as go |
| Lookup by token | `find_by(token_sha256: digest(token))` (`Booking::Booking.with_token`) | `Repo.get_by(Record, token_sha256: Token.digest(token))` (`Calendex.Booking.Bookings.with_token/1`) | sqlc query `BookingByToken` with `digest(token)` (`(*Booking).byToken` in `go/internal/booking/booking.go`) | same as go |
| Booking token gone at start (410) | `Booking::Booking#started?`, checked in `rails/packs/booking/app/controllers/booking/token_controller.rb` | plug `Calendex.Booking.Web.FindBooking` (`phoenix/lib/booking/web/find_booking.ex`) | `(*site).booking` in `go/internal/booking/manage.go` | same as go |
| Raw booking token inside a job | `Booking::Token.seal` / `unseal` (`ActiveSupport::MessageEncryptor`, purpose `booking/token`), used by `Booking::NoticeJob` | `Calendex.Booking.Token.seal/1` / `unseal/1` (`Plug.Crypto.encrypt` / `decrypt`), used by `Calendex.Booking.NoticeJob` | `sealer` in `go/internal/booking/token.go` (AES-256-GCM, additional data `booking/token`), key from `Config.sealKey` in `go/internal/booking/config.go` | same as go |
| Root secret | `config.secret_key_base = ENV.fetch('CALENDEX_SECRET_KEY')` in `rails/config/environments/production.rb` | `secret_key_base` = Base64(SHA-512(`CALENDEX_SECRET_KEY`)) for prod in `phoenix/config/runtime.exs`; fixed strings in `phoenix/config/dev.exs` and `phoenix/config/test.exs` | each node's `Config.SecretKey`, read by `ConfigFromEnv` in `go/internal/auth/config.go`, `go/internal/calendar/config.go`, `go/internal/booking/config.go` | same as go |
| Per-purpose keys | `Rails.application.key_generator.generate_key(purpose, 32)` (PBKDF2 over `secret_key_base`) | `Plug.Crypto.KeyGenerator.generate/3` with a salt per use (`Calendex.Calendar.Encrypted`), or `Plug.Crypto.encrypt` with a salt (`Calendex.Booking.Token`) | `auth.DeriveKey(secret, info)` in `go/internal/auth/key.go` (`hkdf.Key(sha256.New, secret, nil, info, 32)`), called with a distinct `info` string per node: `sessionKeyInfo`, `sealKeyInfo` (calendar), `sealKeyInfo` (booking) | same as go |
| Missing secret | production boot fails (`ENV.fetch`); development reads Rails' generated local secret | production boot fails (`System.fetch_env!`); dev and test use the fixed config strings | with `CALENDEX_ENV=production`, boot fails (`serve` in `go/internal/app/app.go`, go B1); otherwise an empty secret gives a random key per process (`auth.DeriveKey`) | same as go |
| Reading env | per-pack YAML with ERB `ENV.fetch` (for example `rails/packs/calendar/config/calendar.yml`), loaded once by `config_for` in each pack initializer into `Rails.configuration.x.<pack>` | `System.get_env` in `phoenix/config/runtime.exs` into application env; per-node settings modules read it (`Calendex.Calendar.Settings.get/0`, `Calendex.Mail.Settings`) | `os.Getenv` passed as a `getenv func(string) string` from `go/cmd/calendex/main.go` through `app.Run` and `app.Wire` to each node's `ConfigFromEnv` | `go/cmd/calendex-fiber/main.go` wraps it in `withPort`, which defaults `PORT` to 3104 |

## Rails → Phoenix

- `SecureRandom.urlsafe_base64(32)` → Erlang's crypto module plus `Base`. The pipe reads left to right like a method chain.

  ```elixir
    def generate do
      32
      |> :crypto.strong_rand_bytes()
      |> Base.url_encode64(padding: false)
    end
  ```

- `Digest::SHA256.hexdigest(token)` → `:crypto.hash/2`, then lowercase hex. The default `Base.encode16` is uppercase, which would never match a Rails-written digest.

  ```elixir
    def digest(token) do
      :sha256
      |> :crypto.hash(token)
      |> Base.encode16(case: :lower)
    end
  ```

- `ActiveSupport::MessageEncryptor#encrypt_and_sign` with a purpose → `Plug.Crypto.encrypt/3` with a salt, keyed by the endpoint's `secret_key_base`.

  ```elixir
    def seal(token), do: Plug.Crypto.encrypt(secret(), @salt, token)
  ```

- `config.secret_key_base = ENV.fetch(...)` → `config/runtime.exs`, evaluated at boot, including inside a release. Phoenix wants at least 64 bytes, so the build stretches any length with SHA-512.

  ```elixir
    secret_key_base =
      :sha512
      |> :crypto.hash(System.fetch_env!("CALENDEX_SECRET_KEY"))
      |> Base.encode64()
  ```

- `config_for('packs/calendar/config/calendar.yml')` → a keyword list in `runtime.exs`, read back with `Application.fetch_env!/2`:

  ```elixir
  config :calendex, Calendex.Calendar,
    api_base: System.get_env("GOOGLE_API_BASE", "http://localhost:3110"),
    oauth_base: System.get_env("GOOGLE_OAUTH_BASE", "http://localhost:3110"),
    client_id: System.get_env("GOOGLE_CLIENT_ID", "calendex-local"),
    client_secret: System.get_env("GOOGLE_CLIENT_SECRET", "calendex-local-secret"),
    redirect_uri: "http://localhost:#{port}/oauth/callback"
  ```

## Rails → Go (chi)

Go excerpts are verbatim except that gofmt tabs are shown as four spaces (markdownlint MD010).

- `SecureRandom.urlsafe_base64(32)` → `crypto/rand` and unpadded URL-safe base64. Since Go 1.24, `rand.Read` never returns an error, so the build ignores it on purpose.

  ```go
  func newToken() string {
      raw := make([]byte, tokenBytes)
      _, _ = rand.Read(raw) // crypto/rand.Read never fails (Go 1.24+).

      return base64.RawURLEncoding.EncodeToString(raw)
  }
  ```

- `Digest::SHA256.hexdigest` → `sha256.Sum256` returns a fixed-size array, which must be sliced (`sum[:]`) before hex encoding.

  ```go
  func digest(token string) string {
      sum := sha256.Sum256([]byte(token))

      return hex.EncodeToString(sum[:])
  }
  ```

- `Rails.application.key_generator.generate_key(purpose)` → HKDF from the standard library (`crypto/hkdf`, Go 1.24). The `info` string plays the role of Rails' purpose.

  ```go
      // HKDF-SHA256 fails only for a length over 255 hashes; 32 bytes is one.
      key, _ := hkdf.Key(sha256.New, secret, nil, sessionKeyInfo, keyLength)
  ```

- `ENV.fetch` inside YAML → no global reads. Each node has a `Config` struct and a `ConfigFromEnv` that takes the lookup function, so tests pass a map instead of setting process env.

  ```go
  func ConfigFromEnv(getenv func(string) string) Config {
      return Config{
          BaseURL:   "http://localhost:" + cmp.Or(getenv("PORT"), defaultPort),
          SecretKey: getenv("CALENDEX_SECRET_KEY"),
      }
  }
  ```

- `ENV.fetch('X', 'default')` → `cmp.Or(getenv("X"), "default")`: the first non-zero value, so an empty variable also falls back to the default.
- The one place the process env is touched is `main`:

  ```go
      exit(app.Run(context.Background(), os.Getenv, os.Stderr, stack))
  ```

## Rails → go-fiber

- Tokens, digests, keys and config are the go build's. The only change is the port default, applied by decorating `getenv` before any node reads it, so the mailed magic link and the OAuth redirect URI name port 3104:

  ```go
  func withPort(getenv func(string) string) func(string) string {
      return func(key string) string {
          if key == "PORT" {
              return cmp.Or(getenv(key), defaultPort)
          }

          return getenv(key)
      }
  }
  ```

- `TestWithPortDefaultsToGoFibersPort` in `go/cmd/calendex-fiber/main_test.go` pins it. Passing `getenv` as a value is what makes this a three-line wrapper instead of a second config path.

## What differs and why

- **The same token, byte for byte.** All three builds draw 32 bytes and encode them as 43 unpadded URL-safe characters, and all store lowercase hex SHA-256 in `token_sha256`. The Go and Phoenix code cites Rails' `SecureRandom.urlsafe_base64(32)` as the model, because root V12 makes the tables equal across builds and the bench compares databases. A digest written by one build is valid in another.
- **Why the raw token never touches the job table.** The login job receives only the email and issues the token itself. The booking notice job receives the token sealed. A queue table is a database table, and backups and admin tools read it, so storing only the digest in `bookings` would mean little if the raw token sat in `solid_queue_jobs`, `oban_jobs` or `river_job` in plain text.
- **Missing secret: fail fast or run anyway.** Rails and Phoenix use their environments (`RAILS_ENV`, `MIX_ENV`): production refuses to boot without `CALENDEX_SECRET_KEY`, and development or test uses a local or fixed secret. Go had no environment notion, so an empty secret meant a random key per process. That is convenient for tests, but a production Go process started without the variable booted fine, and then sessions end on every restart, sealed booking tokens in queued jobs cannot be opened (the mail goes out without the link, per `Config.sealKey`'s comment), and the stored refresh token becomes unreadable (see `corpus/calendar.md`). Go now mirrors the other two with `CALENDEX_ENV`: `production` without the secret refuses to boot (go B1, root V11), anything else keeps the random key. `bench/run.sh` exports the secret for every build and `CALENDEX_ENV=production` for Go.
- **One secret, separated uses.** All three derive a separate key per purpose instead of using the secret directly: Rails through `key_generator` purposes, Phoenix through salts, and Go through HKDF `info` strings. Go repeated the derivation in three nodes until the go B1 fix moved it into `auth.DeriveKey`: calendar and booking already depend on auth (go/internal C1), so no new package or boundary edge was needed.
- **Phoenix stretches the secret first.** `secret_key_base` must be at least 64 bytes for Phoenix, so `runtime.exs` hashes `CALENDEX_SECRET_KEY` with SHA-512. Rails accepts any length. Go's HKDF accepts any length.
- **When env is read.** All three read env once at boot. Rails reads it while evaluating YAML in initializers, and code afterwards reads only `Rails.configuration.x` (each pack's initializer comment says "no code reads ENV at run time"), although `ENV` itself stays global. Phoenix reads it in `runtime.exs`, which also runs inside a release. Go reads it in `main` and passes values down, so nothing below `main` can see env.
- **Bugs recorded.** No §B row in any build is about tokens or secrets. The closest lesson is from calendar: Phoenix calendar B1 and Go calendar B1 show that defaults chosen for a general case (here an HTTP client pool) must be checked under this repo's load. The missing-secret fallback in Go is the same kind of default and has no invariant pinning it.

## Exercises

1. **Go: refuse to start without a secret when serving for real.** Done with go B1, with `CALENDEX_ENV=production` as the signal. In `go/internal/app/app.go`, make `Wire` (or `serve`) return an error when `CALENDEX_SECRET_KEY` is empty unless an explicit opt-out variable is set. Add a test in `go/internal/app/app_test.go` beside `TestRunReportsAnUnknownTimeZone`, and keep `TestSigningKeyIsRandomWithoutASecret` in `go/internal/auth/config_test.go` green, since the node-level fallback stays for unit tests.
2. **Go: one key-derivation helper.** Done with go B1, as `auth.DeriveKey`. Move the three HKDF copies (`signingKey` in `go/internal/auth/config.go`, `newSealer` in `go/internal/calendar/seal.go`, `sealKey` in `go/internal/booking/config.go`) behind one small function in a new internal package, keeping each node's `info` string. `TestSigningKeyIsDerivedFromTheSecret`, `TestSealOpensBackWithTheSameSecret` and `TestWithoutASecretTheKeyIsRandomPerSealer` must stay green unchanged.
3. **Phoenix: key rotation for the refresh token.** Let `Calendex.Calendar.Encrypted.load/1` in `phoenix/lib/calendar/encrypted.ex` try the current key, then a previous `secret_key_base`, so a rotated `CALENDEX_SECRET_KEY` does not disconnect the calendar. Add a test to `phoenix/test/calendar/encrypted_test.exs` next to "refuses a tampered or foreign ciphertext" that dumps under the old key and loads under the new one.
4. **Phoenix: share the token generator.** `Calendex.Auth.LoginToken.issue/1`, `Calendex.Booking.Token.generate/0` and `Calendex.Calendar.ConnectionController.new/2` each spell out `strong_rand_bytes(32) |> Base.url_encode64(padding: false)`. Extract one function and respect the Boundary deps declared in each node's top module (`use Boundary` in `phoenix/lib/auth/auth.ex`). "hands out a URL-safe token of at least 128 random bits" in `phoenix/test/auth/login_token_test.exs` proves nothing changed, and `mix compile` proves the boundaries still hold.
