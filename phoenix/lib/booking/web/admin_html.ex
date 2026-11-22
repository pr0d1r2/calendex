defmodule Calendex.Booking.Web.AdminHTML do
  @moduledoc """
  `/admin` (booking README): `#admin-nav`, `#logout-form`, table
  `#bookings` with rows `#booking-<id>` (time in the owner's zone, event
  type, name and email, `Booked` or `Cancelled`); none: `#no-bookings`.
  """
  use CalendexWeb, :html

  alias Calendex.Availability.Web.Components
  alias Calendex.Booking.Record
  alias Calendex.Booking.Web.Clock

  @doc "The bookings list, or that there are none."
  @spec index(map()) :: Phoenix.LiveView.Rendered.t()
  def index(assigns) do
    ~H"""
    <Components.header heading="Bookings" flash={@flash} />
    <main>
      <p :if={@bookings == []} id="no-bookings">No bookings from today on.</p>
      <table :if={@bookings != []} id="bookings">
        <thead>
          <tr>
            <th>When ({@time_zone})</th>
            <th>What</th>
            <th>Who</th>
            <th>Status</th>
          </tr>
        </thead>
        <tbody>
          <tr :for={booking <- @bookings} id={"booking-#{booking.id}"}>
            <td>{Clock.span(booking.start_at, booking.end_at, @time_zone)}</td>
            <td>{Map.fetch!(@titles, booking.event_type_id)}</td>
            <td>{booking.name} &lt;<a href={"mailto:#{booking.email}"}>{booking.email}</a>&gt;</td>
            <td>{status(booking)}</td>
          </tr>
        </tbody>
      </table>
    </main>
    """
  end

  defp status(booking) do
    case Record.cancelled?(booking) do
      true -> "Cancelled"
      false -> "Booked"
    end
  end
end
