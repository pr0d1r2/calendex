import Config

# Ecto SQL Sandbox, so tests run `async: true` (phoenix C6).
config :calendex, Calendex.Repo,
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: System.schedulers_online() * 2

config :calendex, CalendexWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4102],
  secret_key_base: "test-only-secret-key-base-not-used-outside-the-test-suite-0123456789",
  server: false

# Jobs run inline in the test that enqueues them, or are asserted enqueued.
config :calendex, Oban, testing: :manual

# Mail stays in the test process (Swoosh.TestAssertions); the one SMTP test
# passes the SMTP adapter itself.
config :calendex, Calendex.Mail.Mailer, adapter: Swoosh.Adapters.Test

config :logger, level: :warning

config :phoenix, :plug_init_mode, :runtime

config :phoenix_live_view, enable_expensive_runtime_checks: true

config :phoenix, sort_verified_routes_query_params: true
