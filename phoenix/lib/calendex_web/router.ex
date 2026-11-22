defmodule CalendexWeb.Router do
  @moduledoc """
  Every path of root §I. Each node's routes, and the browser pipeline they
  pipe through (session, CSRF, root layout), join here with the wave that
  builds the node.

  The router names every node's controllers, which Phoenix calls from the
  compiled routes, so it cannot sit inside the web shell, which depends on
  no node (phoenix C2). It is its own boundary, unchecked both ways: it
  holds routes and pipelines only, and the endpoint plugs it.
  """
  use Boundary, top_level?: true, check: [in: false, out: false]
  use CalendexWeb, :router

  # Every HTML page: the signed session cookie, flash, the root layout
  # (which carries `<meta name="csrf-token">`), CSRF on every state change
  # (.:V11; a refusal is Plug's 403) and the secure browser headers.
  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {CalendexWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers, %{"content-security-policy" => "default-src 'self'"}
  end

  # Bench readiness (root §I): no session, no CSRF, no layout.
  get "/up", CalendexWeb.UpController, :show

  # auth node (auth §I): sign-in by magic link, sign-out.
  scope "/" do
    pipe_through :browser

    get "/login", Calendex.Auth.SessionController, :new
    post "/login", Calendex.Auth.SessionController, :create
    get "/login/:token", Calendex.Auth.SessionController, :show
    post "/logout", Calendex.Auth.SessionController, :delete
  end
end
