defmodule CalendexWeb.RouterTest do
  use ExUnit.Case, async: true

  test "routes GET /up to the readiness check (root §I)" do
    assert %{plug: CalendexWeb.UpController, plug_opts: :show} =
             Phoenix.Router.route_info(CalendexWeb.Router, "GET", "/up", "localhost")
  end
end
