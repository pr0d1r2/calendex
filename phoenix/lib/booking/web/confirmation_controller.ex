defmodule Calendex.Booking.Web.ConfirmationController do
  @moduledoc """
  `GET /b/:token` (root §I): the booking, with cancel and reschedule
  while it is active, or that it was cancelled (booking README).
  """
  use CalendexWeb, :controller

  alias Calendex.Booking.Record
  alias Calendex.Booking.Views
  alias Calendex.Booking.Web.ConfirmationHTML

  plug Calendex.Booking.Web.FindBooking
  plug :put_view, html: ConfirmationHTML

  @doc "The confirmation page."
  @spec show(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def show(conn, _params) do
    booking = conn.assigns.booking

    render(conn, :show,
      title: Views.title(booking),
      cancelled: Record.cancelled?(booking),
      page_title: "Your booking - Calendex"
    )
  end
end
