defmodule Calendex.Availability.Web.OverrideController do
  @moduledoc """
  `/admin/overrides` (root §I): hours added to or removed from one date,
  wall-clock in CALENDEX_TIME_ZONE (availability:T2, availability:V2,
  .:V3), owner only (.:V11). Form fields `override[date]`,
  `override[start_time]`, `override[end_time]`, `override[kind]`
  (`add` | `remove`); the actions are `Calendex.Availability.Web.Ranges`'.
  """
  use CalendexWeb, :controller

  alias Calendex.Availability.DateOverride
  alias Calendex.Availability.Web.Ranges

  plug Calendex.Auth.RequireOwner

  @page %{schema: DateOverride, path: "/admin/overrides", heading: "Date overrides"}

  @doc "GET /admin/overrides"
  @spec index(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def index(conn, _params), do: Ranges.index(conn, @page)

  @doc "POST /admin/overrides"
  @spec create(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def create(conn, %{"override" => params}) when is_map(params),
    do: Ranges.create(conn, @page, params)

  @doc "DELETE /admin/overrides/:id"
  @spec delete(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def delete(conn, %{"id" => id}), do: Ranges.delete(conn, @page, id)
end
