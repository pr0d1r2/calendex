defmodule CalendexWeb.Endpoint do
  @moduledoc """
  HTTP on 3102 (phoenix C7) and the LiveView socket at `/live` (root §I ws).
  Phoenix's and LiveView's browser clients are served straight from their
  packages, so the versions follow mix.lock and no Node build exists.
  """
  use Phoenix.Endpoint, otp_app: :calendex

  # The cookie ends when the owner session does, 14 days after sign-in
  # (.:V11, `Calendex.Auth.max_age/0`, which checks the sign-in time too;
  # the shell names no node, phoenix C2).
  @session_options [
    store: :cookie,
    key: "_calendex_key",
    signing_salt: "Wq7Ff2cZ",
    same_site: "Lax",
    max_age: 14 * 24 * 60 * 60
  ]

  # Local only (root C3): the socket accepts pages served from this machine.
  socket "/live", Phoenix.LiveView.Socket,
    websocket: [
      check_origin: ["//localhost", "//127.0.0.1"],
      connect_info: [session: @session_options]
    ],
    longpoll: [
      check_origin: ["//localhost", "//127.0.0.1"],
      connect_info: [session: @session_options]
    ]

  plug Plug.Static,
    at: "/",
    from: :calendex,
    gzip: false,
    only: CalendexWeb.static_paths()

  plug Plug.Static, at: "/vendor", from: {:phoenix, "priv/static"}, only: ~w(phoenix.min.js)

  plug Plug.Static,
    at: "/vendor",
    from: {:phoenix_live_view, "priv/static"},
    only: ~w(phoenix_live_view.min.js)

  if code_reloading? do
    plug Phoenix.CodeReloader
    plug Phoenix.Ecto.CheckRepoStatus, otp_app: :calendex
  end

  plug Plug.RequestId
  plug Plug.Telemetry, event_prefix: [:phoenix, :endpoint]

  plug Plug.Parsers,
    parsers: [:urlencoded, :multipart],
    pass: ["*/*"]

  plug Plug.MethodOverride
  plug Plug.Head
  plug Plug.Session, @session_options
  plug CalendexWeb.Router
end
