defmodule Calendex.CalendarTest do
  use ExUnit.Case, async: true

  alias Calendex.HubGraph

  test "boundary deps are the hub graph's (phoenix/lib V1)" do
    assert HubGraph.boundary_deps(Calendex.Calendar) == HubGraph.hub_deps("calendar")
  end
end
