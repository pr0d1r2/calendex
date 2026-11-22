defmodule Calendex.DataCase do
  @moduledoc """
  Case for tests that touch the database: each test owns an Ecto SQL
  Sandbox connection, shared only when the test is not `async` (phoenix C6).
  """
  # Test support reaches into every boundary; no node depends on it.
  use Boundary, top_level?: true, check: [in: false, out: false]
  use ExUnit.CaseTemplate

  alias Ecto.Adapters.SQL.Sandbox

  using do
    quote do
      alias Calendex.Repo

      import Ecto
      import Ecto.Changeset
      import Ecto.Query
    end
  end

  setup tags do
    setup_sandbox(tags)
    :ok
  end

  @doc "Checks out a sandbox connection for the test process."
  @spec setup_sandbox(map()) :: :ok
  def setup_sandbox(tags) do
    pid = Sandbox.start_owner!(Calendex.Repo, shared: not tags[:async])
    on_exit(fn -> Sandbox.stop_owner(pid) end)
  end
end
