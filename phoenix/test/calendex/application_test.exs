defmodule Calendex.ApplicationTest do
  use ExUnit.Case, async: true

  test "supervises the Repo, Oban, PubSub and the endpoint (phoenix C4, C7)" do
    children = Supervisor.which_children(Calendex.Supervisor)
    ids = Enum.map(children, fn {id, _pid, _type, _modules} -> id end)

    assert Calendex.Repo in ids
    assert Oban in ids
    assert Phoenix.PubSub.Supervisor in ids
    assert CalendexWeb.Endpoint in ids
  end

  test "hands a configuration change to the endpoint" do
    assert Calendex.Application.config_change([], [], []) == :ok
  end
end
