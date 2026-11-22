defmodule Calendex.SlotsTest do
  use ExUnit.Case, async: true

  alias Calendex.HubGraph

  test "boundary deps are the hub graph's (phoenix/lib V1)" do
    assert HubGraph.boundary_deps(Calendex.Slots) == HubGraph.hub_deps("slots")
  end
end
