defmodule Calendex.AuthTest do
  use ExUnit.Case, async: true

  alias Calendex.Auth
  alias Calendex.HubGraph

  test "boundary deps are the hub graph's (phoenix/lib V1)" do
    assert HubGraph.boundary_deps(Auth) == HubGraph.hub_deps("auth")
  end

  test "session_key/0 is the one key auth sets" do
    assert Auth.session_key() == "owner"
  end

  describe "owner?/1 (.:V11)" do
    test "is true for the owner session" do
      assert Auth.owner?(%{"owner" => true})
    end

    test "is false for an empty session" do
      refute Auth.owner?(%{})
    end

    test "is false for any other value under the key" do
      refute Auth.owner?(%{"owner" => "yes"})
    end
  end
end
