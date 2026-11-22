defmodule Calendex.Booking.Web.AdminController do
  @moduledoc """
  `GET /admin` (root §I): the owner's bookings ending today (UTC, as
  Rails' `Time.current`) or later, by start, at most 500, cancelled ones
  marked (booking:T4). Owner only (.:V11).
  """
  use CalendexWeb, :controller

  alias Calendex.Availability
  alias Calendex.Booking.Bookings
  alias Calendex.Booking.Views
  alias Calendex.Booking.Web.AdminHTML

  @limit 500

  plug Calendex.Auth.RequireOwner
  plug :put_view, html: AdminHTML

  @doc "The bookings list."
  @spec index(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def index(conn, _params) do
    since = DateTime.new!(Date.utc_today(), ~T[00:00:00])
    bookings = Bookings.ending_since(since, @limit)

    render(conn, :index,
      bookings: bookings,
      titles: Views.titles(bookings),
      time_zone: Availability.time_zone(),
      page_title: "Bookings - Calendex"
    )
  end
end
