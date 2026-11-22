defmodule CalendexWeb.UpController do
  @moduledoc "GET /up: 200 when the database answers, else 503 (root §I, bench readiness)."
  use CalendexWeb, :controller

  alias Calendex.Repo
  alias Ecto.Adapters.SQL

  @doc "Answers whether the database takes a query."
  @spec show(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def show(conn, _params) do
    case SQL.query(Repo, "SELECT 1", []) do
      {:ok, _result} -> send_resp(conn, 200, "OK")
      {:error, _reason} -> send_resp(conn, 503, "database unreachable")
    end
  end
end
