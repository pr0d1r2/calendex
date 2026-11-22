defmodule CalendexWebTest do
  use ExUnit.Case, async: true

  alias Calendex.HubGraph

  test "serves only the assets directory and robots.txt from priv/static" do
    assert CalendexWeb.static_paths() == ["assets", "robots.txt"]
  end

  test "the web shell depends on the core shell and on no node (phoenix C2)" do
    opts = HubGraph.boundary_opts(CalendexWeb)

    assert Keyword.fetch!(opts, :deps) == [Calendex]
  end
end
