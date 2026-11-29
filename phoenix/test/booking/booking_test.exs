defmodule Calendex.BookingTest do
  use Calendex.DataCase, async: true

  import Calendex.Booking.Factory

  alias Calendex.Booking
  alias Calendex.Booking.Events
  alias Calendex.Booking.Summary
  alias Calendex.HubGraph

  test "boundary deps are the hub graph's (phoenix/lib V1)" do
    assert HubGraph.boundary_deps(Calendex.Booking) == HubGraph.hub_deps("booking")
  end

  test "hands bookings out as values (booking README public API)" do
    start = first()
    booking = book(Calendex.Availability.Factory.offering(), start)

    assert %Summary{} = Booking.find(booking.id)
    assert %Calendex.Mail.Booking{url: nil} = Booking.mail(booking.id)
    assert [%Summary{}] = Booking.upcoming(start, DateTime.add(start, 1, :day))

    assert booking.id
           |> Booking.find()
           |> Booking.active?()

    assert Booking.follow({__MODULE__, :none}, fn _kind, _id -> :ok end) == :ok
    Events.unfollow({__MODULE__, :none})
  end
end
