defmodule Calendex.Booking.Web.CancellationController do
  @moduledoc """
  `POST /b/:token/cancel` (root §I): cancels, 303 `/b/:token`. The
  calendar event is deleted and METHOD:CANCEL mailed by `NoticeJob`
  (.:V7). A second cancel changes nothing and mails nothing.
  """
  use CalendexWeb, :controller

  alias Calendex.Booking.Booker
  alias Calendex.Booking.Web.Pages

  plug Calendex.Booking.Web.FindBooking

  @doc "Cancels the booking."
  @spec create(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def create(conn, _params) do
    %{booking: booking, token: token} = conn.assigns
    Booker.cancel(booking, token, DateTime.utc_now())
    Pages.see_other(conn, "/b/" <> token)
  end
end
