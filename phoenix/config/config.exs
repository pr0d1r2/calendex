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
# added here with the worker; none exists yet.
config :calendex, Oban,
  engine: Oban.Engines.Basic,
  repo: Calendex.Repo,
  queues: []

config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

config :phoenix, :json_library, Jason

import_config "#{config_env()}.exs"
