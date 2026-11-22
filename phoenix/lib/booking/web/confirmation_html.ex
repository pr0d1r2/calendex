defmodule Calendex.Booking.Web.ConfirmationHTML do
  @moduledoc """
  The `/b/:token` page (booking README): `#booking-status`
  (`data-status="active|cancelled"`), `#booking-when` in the booker's
  zone, `#meet-link` when there is one, and while active
  `#reschedule-link` and the form `#cancel-form`.
  """
  use CalendexWeb, :html

  alias Calendex.Booking.Web.Clock

  @doc "The booking as its booker sees it; `cancelled` is whether it was."
  @spec show(map()) :: Phoenix.LiveView.Rendered.t()
  def show(assigns) do
    ~H"""
    <main>
      <h1 :if={@cancelled} id="booking-status" data-status="cancelled">Cancelled: {@title}</h1>
      <h1 :if={!@cancelled} id="booking-status" data-status="active">Booked: {@title}</h1>
      <p id="booking-when">
        {Clock.span(@booking.start_at, @booking.end_at, @booking.tz)} ({@booking.tz})
      </p>
      <p :if={@booking.meet_url && !@cancelled}>
        <a href={@booking.meet_url} id="meet-link">Google Meet</a>
      </p>
      <div :if={!@cancelled}>
        <p><a href={"/b/#{@token}/reschedule"} id="reschedule-link">Pick another time</a></p>
        <.form for={%{}} action={"/b/#{@token}/cancel"} id="cancel-form">
          <button type="submit">Cancel the booking</button>
        </.form>
      </div>
    </main>
    """
  end
end
