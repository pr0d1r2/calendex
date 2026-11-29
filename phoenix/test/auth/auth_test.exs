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

  describe "owner?/2 (.:V11)" do
    @signed_in ~U[2026-12-01 10:00:00Z]

    test "is true for the owner session, until 14 days after sign-in" do
      session = Auth.session(@signed_in)
      assert Auth.owner?(session, @signed_in)
      assert Auth.owner?(session, DateTime.add(@signed_in, 14 * 86_400 - 1))
    end

    # .:V11: the owner flag had no age; a stolen cookie stayed valid.
    test "is false from 14 days after sign-in on (.:V11)" do
      session = Auth.session(@signed_in)
      refute Auth.owner?(session, DateTime.add(@signed_in, 14, :day))
      refute Auth.owner?(session, DateTime.add(@signed_in, 30, :day))
    end

    test "is false for a sign-in time ahead of now" do
      before = DateTime.add(@signed_in, -1, :minute)
      session = Auth.session(@signed_in)
      refute Auth.owner?(session, before)
    end

    test "is false for an empty session" do
      refute Auth.owner?(%{})
    end

    test "is false for any other value under the key, the old flag too" do
      refute Auth.owner?(%{"owner" => "yes"})
      refute Auth.owner?(%{"owner" => true})
    end

    test "max_age/0 is 14 days in seconds" do
      assert Auth.max_age() == 14 * 86_400
    end
  end
end
