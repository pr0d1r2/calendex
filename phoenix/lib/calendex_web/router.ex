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
  # Its own boundary: routes name node controllers, so every reference the
  # router makes is checked against these deps (add a node when it mounts
  # routes). Only references INTO the router go unchecked: the endpoint and
  # verified routes in the web shell must reach it, and a node's job may reach
  # the endpoint, so checking them would close a cycle (phoenix B1).
  use Boundary,
    top_level?: true,
    deps: [
      CalendexWeb,
      Calendex.Auth,
      Calendex.Availability,
      Calendex.Calendar,
      Calendex.Booking
    ],
    check: [in: false]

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

  # calendar node (calendar §I): connect & disconnect Google Calendar; the
  # OAuth callback sits behind the owner session like every admin page.
  scope "/" do
    pipe_through :browser

    get "/admin/calendar", Calendex.Calendar.ConnectionController, :show
    get "/admin/calendar/connect", Calendex.Calendar.ConnectionController, :new
    post "/admin/calendar/disconnect", Calendex.Calendar.ConnectionController, :delete
    get "/oauth/callback", Calendex.Calendar.ConnectionController, :create
  end

  # availability node (availability §I, README): event types CRUD, weekly
  # ranges at /admin/availability, date overrides; each controller plugs
  # the admin guard itself.
  scope "/admin" do
    pipe_through :browser

    resources "/event_types", Calendex.Availability.Web.EventTypeController, except: [:show]

    resources "/availability", Calendex.Availability.Web.RuleController,
      only: [:index, :create, :delete]

    resources "/overrides", Calendex.Availability.Web.OverrideController,
      only: [:index, :create, :delete]
  end

  # booking node (booking §I, README): drawn last, since `/:slug` takes any
  # one segment and `/:slug/bookings` any two ending so; `/admin`, `/b/...`,
  # `/login`, `/logout`, `/oauth/callback` and `/up` are matched first, and
  # availability refuses those slugs. The slot page is a LiveView the
  # controller renders (phoenix C3).
  scope "/", Calendex.Booking.Web do
    pipe_through :browser

    get "/admin", AdminController, :index
    get "/b/:token", ConfirmationController, :show
    post "/b/:token/cancel", CancellationController, :create
    get "/b/:token/reschedule", RescheduleController, :new
    post "/b/:token/reschedule", RescheduleController, :create
    get "/", EventTypeController, :index
    get "/:slug", EventTypeController, :show
    post "/:slug/bookings", BookingController, :create
  end
end
