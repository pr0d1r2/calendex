defmodule Calendex.Booking.EventsTest do
  use ExUnit.Case, async: true

  alias Calendex.Booking.Events

  test "names one telemetry event per change (Rails Booking::EVENTS)" do
    assert Events.names() == %{
             booked: [:calendex, :booking, :booked],
             rescheduled: [:calendex, :booking, :rescheduled],
             cancelled: [:calendex, :booking, :cancelled]
           }
  end

  test "announces a change with the booking id" do
    ref = :telemetry_test.attach_event_handlers(self(), [[:calendex, :booking, :booked]])
    assert Events.announce(:booked, 42) == :ok
    assert_received {[:calendex, :booking, :booked], ^ref, %{}, %{id: 42}}
  end
end
