defmodule Calendex.Booking.Web.RescheduleHTML do
  @moduledoc """
  `GET /b/:token/reschedule` (booking README): one form
  `#reschedule-form` posting `start_at` to `/b/:token/reschedule`, its
  slot buttons the week's days, and `#keep-time` back to the booking.
  """
  use CalendexWeb, :html

  alias Calendex.Booking.Web.Days

  @doc "The week's free times for the booking's event type."
  @spec new(map()) :: Phoenix.LiveView.Rendered.t()
  def new(assigns) do
    ~H"""
    <main>
      <h1>Pick a new time for {@week.offering.name}</h1>
      <p><a href={"/b/#{@token}"} id="keep-time">Keep the current time</a></p>
      <.form for={%{}} action={"/b/#{@token}/reschedule"} id="reschedule-form">
        <Days.days week={@week} path={"/b/#{@token}/reschedule"} />
      </.form>
    </main>
    """
  end
end
