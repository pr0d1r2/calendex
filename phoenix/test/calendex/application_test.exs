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

  # A job stuck executing after a crash would hold its booking's later
  # notice jobs back for good (booking Turn, .:V6); finished jobs pile up.
  test "configures Oban's Lifeline and Pruner (phoenix C4)" do
    oban = Application.fetch_env!(:calendex, Oban)
    assert oban[:lifeline] == [rescue_after: {5, :minutes}]
    assert oban[:pruner] == [max_age: {1, :day}]
    started = Keyword.delete(oban, :testing)
    assert Oban.Config.validate(started) == :ok
  end

  test "hands a configuration change to the endpoint" do
    assert Calendex.Application.config_change([], [], []) == :ok
  end
end

defmodule Calendex.RuntimeConfigTest do
  # .:V11: production refuses to boot without CALENDEX_SECRET_KEY. Reads
  # config/runtime.exs as the release does at boot, for env :prod. It
  # changes process-wide env vars, so the module runs alone (not async).
  use ExUnit.Case, async: false

  @runtime "config/runtime.exs"
  @vars ["CALENDEX_SECRET_KEY", "DATABASE_URL"]

  setup do
    saved = Map.new(@vars, &{&1, System.get_env(&1)})
    System.put_env("DATABASE_URL", "postgres://postgres@localhost:5432/calendex_prod_check")

    on_exit(fn ->
      Enum.each(saved, fn
        {var, nil} -> System.delete_env(var)
        {var, value} -> System.put_env(var, value)
      end)
    end)
  end

  test "prod refuses to boot without CALENDEX_SECRET_KEY (.:V11)" do
    System.delete_env("CALENDEX_SECRET_KEY")

    error = assert_raise System.EnvError, fn -> Config.Reader.read!(@runtime, env: :prod) end
    assert error.env == "CALENDEX_SECRET_KEY"
  end

  test "prod derives the endpoint's 64-byte secret_key_base from CALENDEX_SECRET_KEY" do
    System.put_env("CALENDEX_SECRET_KEY", "short")

    endpoint = Config.Reader.read!(@runtime, env: :prod)[:calendex][CalendexWeb.Endpoint]
    assert byte_size(Base.decode64!(endpoint[:secret_key_base])) == 64
  end
end
