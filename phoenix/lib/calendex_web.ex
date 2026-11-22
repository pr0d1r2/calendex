defmodule CalendexWeb do
  @moduledoc """
  The web shell: endpoint, router, layouts, error pages and `/up`, plus the
  `use CalendexWeb, :controller | :html | :live_view` helpers each node's
  web modules start from (phoenix C2). The router names a node's
  controllers and LiveViews by alias only, so the shell depends on no node
  and every node may depend on the shell.

      use CalendexWeb, :controller
      use CalendexWeb, :html
  """
  use Boundary, deps: [Calendex], exports: [Endpoint, Layouts, UpController]

  @doc "Directories and files Plug.Static serves from priv/static."
  @spec static_paths() :: [String.t()]
  def static_paths, do: ~w(assets robots.txt)

  @doc false
  @spec router() :: Macro.t()
  def router do
    quote do
      use Phoenix.Router, helpers: false

      import Plug.Conn
      import Phoenix.Controller
      import Phoenix.LiveView.Router
    end
  end

  @doc false
  @spec controller() :: Macro.t()
  def controller do
    quote do
      use Phoenix.Controller, formats: [:html]

      import Plug.Conn

      unquote(verified_routes())
    end
  end

  @doc false
  @spec live_view() :: Macro.t()
  def live_view do
    quote do
      use Phoenix.LiveView

      unquote(html_helpers())
    end
  end

  @doc false
  @spec html() :: Macro.t()
  def html do
    quote do
      use Phoenix.Component

      import Phoenix.Controller,
        only: [get_csrf_token: 0, view_module: 1, view_template: 1]

      unquote(html_helpers())
    end
  end

  defp html_helpers do
    quote do
      import Phoenix.HTML

      alias Phoenix.LiveView.JS

      unquote(verified_routes())
    end
  end

  @doc false
  @spec verified_routes() :: Macro.t()
  def verified_routes do
    quote do
      use Phoenix.VerifiedRoutes,
        endpoint: CalendexWeb.Endpoint,
        router: CalendexWeb.Router,
        statics: CalendexWeb.static_paths()
    end
  end

  @doc "Dispatches `use CalendexWeb, which` to the helper named `which`."
  defmacro __using__(which) when is_atom(which) do
    apply(__MODULE__, which, [])
  end
end
