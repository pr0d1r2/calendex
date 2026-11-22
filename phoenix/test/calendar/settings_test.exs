defmodule Calendex.Calendar.SettingsTest do
  use ExUnit.Case, async: true

  alias Calendex.Calendar.Settings

  test "defaults to the local fake Google and this server's callback (root §I)" do
    assert %Settings{
             api_base: "http://localhost:3110",
             oauth_base: "http://localhost:3110",
             client_id: "calendex-local",
             client_secret: "calendex-local-secret",
             redirect_uri: "http://localhost:3102/oauth/callback"
           } = Settings.get()
  end

  test "gives every request 2 s (calendar:V3, .:V5)" do
    assert Settings.get().timeout == 2_000
  end

  test "overrides settings for the calling process only" do
    Settings.override(api_base: "http://localhost:1")
    task = Task.async(fn -> Process.get({Settings, :override}) end)
    other = Task.await(task)

    assert {Settings.get().api_base, Settings.get().oauth_base, other} ==
             {"http://localhost:1", "http://localhost:3110", nil}
  end
end
