defmodule Calendex.Booking.LookupTest do
  use Calendex.DataCase, async: true

  import Calendex.Booking.Factory

  alias Calendex.Booking.Events
  alias Calendex.Booking.Lookup
  alias Calendex.Booking.Summary

  setup do
    %{offering: Calendex.Availability.Factory.offering(), start: first()}
  end

  test "find/1 answers a Summary or nil", %{offering: offering, start: start} do
    booking = book(offering, start)
    assert %Summary{id: id} = Lookup.find(booking.id)
    assert id == booking.id
    assert Lookup.find(0) == nil
  end

  test "mail/1 answers the mail value without the token link, or nil", %{
    offering: offering,
    start: start
  } do
    booking = book(offering, start)
    assert %Calendex.Mail.Booking{url: nil} = Lookup.mail(booking.id)
    assert Lookup.mail(0) == nil
  end

  test "upcoming/2 lists active bookings starting in the range", %{
    offering: offering,
    start: start
  } do
    booking = book(offering, start)
    assert [%Summary{id: id}] = Lookup.upcoming(start, DateTime.add(start, 1, :hour))
    assert id == booking.id
    later = DateTime.add(start, 1, :hour)
    assert Lookup.upcoming(later, DateTime.add(later, 1, :hour)) == []
  end

  test "follow/2 registers a follower of booking changes (.:V8)" do
    name = {__MODULE__, :follower}
    assert Lookup.follow(name, fn _kind, _id -> :ok end) == :ok
    Events.unfollow(name)
  end
end
