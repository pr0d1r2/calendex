defmodule CalendexWeb.ConnCase do
  @moduledoc """
  Case for tests that drive the endpoint over a `Plug.Conn`, each in its own
  Ecto SQL Sandbox transaction, so they run `async: true` (phoenix C6).
  """
  # Test support reaches into every boundary; no node depends on it.
  use Boundary, top_level?: true, check: [in: false, out: false]
  use ExUnit.CaseTemplate

  using do
    quote do
      @endpoint CalendexWeb.Endpoint

      use CalendexWeb, :verified_routes

      import Plug.Conn
      import Phoenix.ConnTest
    end
  end

  setup tags do
    Calendex.DataCase.setup_sandbox(tags)
    {:ok, conn: Phoenix.ConnTest.build_conn()}
  end
end
