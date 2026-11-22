defmodule Calendex.Booking.Web.EventTypeController do
  @moduledoc """
  The booker's way in (root §I): `GET /` lists the active event types,
  `GET /:slug?week&tz` renders the slot page LiveView (.:V3, .:V4, .:V5);
  an unknown or inactive slug is the 404 problem page.
  """
  use CalendexWeb, :controller

  import Phoenix.LiveView.Controller

  alias Calendex.Availability
  alias Calendex.Booking.Web.EventTypeHTML
  alias Calendex.Booking.Web.Pages
  alias Calendex.Booking.Web.SlotLive

  plug :put_view, html: EventTypeHTML

  @doc "GET /: the active event types, by name."
  @spec index(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def index(conn, _params) do
    render(conn, :index,
      offerings: Availability.event_types(),
      page_title: "Book a meeting - Calendex"
    )
  end

  @doc "GET /:slug: the slot page of the week and zone asked for."
  @spec show(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def show(conn, %{"slug" => slug} = params) do
    case Availability.event_type(slug) do
      nil ->
        Pages.problem(conn, :not_found)

      _offering ->
        session = %{"slug" => slug, "week" => params["week"], "tz" => params["tz"]}
        live_render(conn, SlotLive, session: session)
    end
  end
end
