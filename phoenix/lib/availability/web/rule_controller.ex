defmodule Calendex.Availability.Web.RuleController do
  @moduledoc """
  `/admin/availability` (root §I): the owner's weekly hours, wall-clock in
  CALENDEX_TIME_ZONE (availability:T2, availability:V2, .:V4), owner
  only (.:V11). Form fields `rule[weekday]`, `rule[start_time]`,
  `rule[end_time]`; the actions are `Calendex.Availability.Web.Ranges`'.
  """
  use CalendexWeb, :controller

  alias Calendex.Availability.AvailabilityRule
  alias Calendex.Availability.Web.Ranges

  plug Calendex.Auth.RequireOwner

  @page %{schema: AvailabilityRule, path: "/admin/availability", heading: "Weekly availability"}

  @doc "GET /admin/availability"
  @spec index(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def index(conn, _params), do: Ranges.index(conn, @page)

  @doc "POST /admin/availability"
  @spec create(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def create(conn, %{"rule" => params}) when is_map(params),
    do: Ranges.create(conn, @page, params)

  @doc "DELETE /admin/availability/:id"
  @spec delete(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def delete(conn, %{"id" => id}), do: Ranges.delete(conn, @page, id)
end
