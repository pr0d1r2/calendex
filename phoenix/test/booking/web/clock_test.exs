defmodule Calendex.Booking.Web.ClockTest do
  use ExUnit.Case, async: true

  alias Calendex.Booking.Web.Clock

  test "writes Rails' booking formats (booking_day, booking_clock, booking_moment)" do
    assert Clock.day(~D[2026-12-07]) == "Monday 7 December 2026"
    assert Clock.clock(~U[2026-12-07 08:05:00Z]) == "08:05"

    assert Clock.moment(~U[2026-12-07 08:00:00Z], "Europe/Warsaw") ==
             "Monday 7 December 2026, 09:00"
  end

  test "writes a span in the zone (.:V4)" do
    assert Clock.span(~U[2026-12-07 08:00:00Z], ~U[2026-12-07 08:30:00Z], "Europe/Warsaw") ==
             "Monday 7 December 2026, 09:00-09:30"
  end
end
