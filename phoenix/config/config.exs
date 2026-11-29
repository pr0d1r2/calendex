# Compile-time configuration shared by every environment. Anything read from
# the environment (root §I env) lives in config/runtime.exs.
import Config

config :calendex,
  ecto_repos: [Calendex.Repo],
  generators: [timestamp_type: :utc_datetime_usec]

config :calendex, Calendex.Repo, migration_timestamps: [type: :utc_datetime_usec]

config :calendex, CalendexWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [formats: [html: CalendexWeb.ErrorHTML], layout: false],
  pubsub_server: Calendex.PubSub,
  live_view: [signing_salt: "tTq1v3SgbV9lJ2xk"]

# Oban on the same PostgreSQL (phoenix C4). Each worker gets its own queue,
# added here with the worker; 3 runs at once, as Rails' 3 job threads.
# Lifeline frees a job left executing by a crash after 5 min (a notice job
# runs seconds; one stuck would hold its booking's later notice jobs back
# for good, booking Turn); Pruner drops finished jobs after a day.
config :calendex, Oban,
  engine: Oban.Engines.Basic,
  repo: Calendex.Repo,
  queues: [auth_magic_link: 3, booking_notice: 3, reminder: 3],
  lifeline: [rescue_after: {5, :minutes}],
  pruner: [max_age: {1, :day}]

# Mail over SMTP (root C7); Calendex.Mail passes the relay read from
# SMTP_URL (config/runtime.exs) on every delivery. gen_smtp settles TLS and
# AUTH with what the server offers: Mailpit offers neither by default.
config :calendex, Calendex.Mail.Mailer,
  adapter: Swoosh.Adapters.SMTP,
  tls: :if_available,
  auth: :if_available,
  no_mx_lookups: true,
  retries: 1

# No Swoosh API adapter (no HTTP client) and no local mailbox preview.
config :swoosh, api_client: false, local: false

config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

config :phoenix, :json_library, Jason

import_config "#{config_env()}.exs"
