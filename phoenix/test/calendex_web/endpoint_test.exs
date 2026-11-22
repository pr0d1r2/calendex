defmodule CalendexWeb.EndpointTest do
  use CalendexWeb.ConnCase, async: true

  defp body(conn, path) do
    conn
    |> get(path)
    |> response(200)
  end

  test "serves the stylesheet and the app script from priv/static", %{conn: conn} do
    assert body(conn, "/assets/app.css") =~ "font-family"
    assert body(conn, "/assets/app.js") =~ "LiveSocket"
  end

  test "serves the Phoenix and LiveView clients from their packages", %{conn: conn} do
    assert body(conn, "/vendor/phoenix.min.js") =~ "Phoenix"
    assert body(conn, "/vendor/phoenix_live_view.min.js") =~ "LiveView"
  end

  test "mounts the LiveView socket at /live (root §I ws)" do
    paths = Enum.map(CalendexWeb.Endpoint.__sockets__(), &elem(&1, 0))

    assert "/live" in paths
  end
end
