# Read at boot in every environment, including the release (phoenix C7).
# One PostgreSQL server (root C2), reached through DATABASE_URL (root §I).
# In dev and test the URL names the server and each environment names its
# own database; CALENDEX_WORKER, set by the dev shell in a linked worktree,
# keeps wave workers apart, and MIX_TEST_PARTITION keeps `mix test
# --partitions` workers apart (root C2); CALENDEX_DATABASE names another
# one (the gate's schema-from-empty check). In prod the URL names the
# database.
import Config

server_url = System.get_env("DATABASE_URL", "postgres://postgres@localhost:5432")
worker = System.get_env("CALENDEX_WORKER", "")
port = String.to_integer(System.get_env("PORT") || "3102")

database =
  System.get_env("CALENDEX_DATABASE") ||
    case config_env() do
      :dev -> "calendex_phoenix_dev#{worker}"
      :test -> "calendex_phoenix_test#{worker}#{System.get_env("MIX_TEST_PARTITION")}"
      :prod -> nil
    end

# The mail node's settings from root §I env, read once at boot; defaults
# are the local Mailpit (root §I ports) and the contract suite's owner.
config :calendex, Calendex.Mail,
  owner_email: System.get_env("CALENDEX_OWNER_EMAIL", "owner@example.com"),
  smtp_url: System.get_env("SMTP_URL", "smtp://localhost:1025")

# The calendar node's settings from root §I env, read once at boot; the
# defaults are the local fake Google (root C5, port 3110), which serves the
# API and OAuth on one host. The OAuth redirect is this server, from PORT,
# never the request Host header.
config :calendex, Calendex.Calendar,
  api_base: System.get_env("GOOGLE_API_BASE", "http://localhost:3110"),
  oauth_base: System.get_env("GOOGLE_OAUTH_BASE", "http://localhost:3110"),
  client_id: System.get_env("GOOGLE_CLIENT_ID", "calendex-local"),
  client_secret: System.get_env("GOOGLE_CLIENT_SECRET", "calendex-local-secret"),
  redirect_uri: "http://localhost:#{port}/oauth/callback"

# The availability node's zone (root §I CALENDEX_TIME_ZONE, .:V4); the
# default is the contract suite's. An unknown zone stops the boot rather
# than every slot page (availability README).
time_zone = System.get_env("CALENDEX_TIME_ZONE", "Europe/Warsaw")

case DateTime.now(time_zone, Tz.TimeZoneDatabase) do
  {:ok, _now} -> :ok
  {:error, reason} -> raise "CALENDEX_TIME_ZONE #{inspect(time_zone)}: #{reason}"
end

config :calendex, Calendex.Availability, time_zone: time_zone

if database do
  database_url =
    server_url
    |> URI.parse()
    |> Map.put(:path, "/" <> database)
    |> URI.to_string()

  config :calendex, Calendex.Repo, url: database_url
  config :calendex, CalendexWeb.Endpoint, http: [port: port]
end

if config_env() == :prod do
  # Phoenix production guidance sized to the machine (root C8): default
  # schedulers, one database connection per scheduler.
  pool_size =
    "POOL_SIZE"
    |> System.get_env("#{System.schedulers_online()}")
    |> String.to_integer()

  config :calendex, Calendex.Repo,
    url: System.fetch_env!("DATABASE_URL"),
    pool_size: pool_size

  # CALENDEX_SECRET_KEY (root §I) seeds the cookie and LiveView signing key;
  # SHA-512 stretches any length to the 64 bytes Phoenix requires.
  secret_key_base =
    :sha512
    |> :crypto.hash(System.fetch_env!("CALENDEX_SECRET_KEY"))
    |> Base.encode64()

  config :calendex, CalendexWeb.Endpoint,
    server: true,
    url: [host: "localhost", port: port, scheme: "http"],
    http: [ip: {127, 0, 0, 1}, port: port],
    secret_key_base: secret_key_base
end
