defmodule Calendex.MailTest do
  use ExUnit.Case, async: true

  alias Calendex.HubGraph

  test "boundary deps are the hub graph's (phoenix/lib V1)" do
    assert HubGraph.boundary_deps(Calendex.Mail) == HubGraph.hub_deps("mail")
  end
end
