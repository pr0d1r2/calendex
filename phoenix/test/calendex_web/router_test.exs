defmodule CalendexWeb.RouterTest do
  use ExUnit.Case, async: true

  alias Calendex.Auth.SessionController
  alias CalendexWeb.Router

  defp route(verb, path), do: Phoenix.Router.route_info(Router, verb, path, "localhost")

  test "routes GET /up to the readiness check (root §I)" do
    assert %{plug: CalendexWeb.UpController, plug_opts: :show} = route("GET", "/up")
  end

  test "routes /login and /logout to the auth node (root §I, auth §I)" do
    assert %{plug: SessionController, plug_opts: :new} = route("GET", "/login")
    assert %{plug: SessionController, plug_opts: :create} = route("POST", "/login")
    assert %{plug: SessionController, plug_opts: :show} = route("GET", "/login/t0k3n")
    assert %{plug: SessionController, plug_opts: :delete} = route("POST", "/logout")
  end

  test "sends the auth routes through the browser pipeline (session, CSRF)" do
    assert %{pipe_through: [:browser]} = route("POST", "/logout")
  end
end
