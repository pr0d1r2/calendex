defmodule CalendexTest do
  use ExUnit.Case, async: true

  alias Calendex.HubGraph

  test "the core shell names no node and exports the Repo (phoenix C2)" do
    opts = HubGraph.boundary_opts(Calendex)

    assert Keyword.fetch!(opts, :deps) == []
    assert Keyword.fetch!(opts, :exports) == [Repo]
  end
end
