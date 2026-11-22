defmodule Calendex.Booking.GridTest do
  use Calendex.DataCase, async: true

  import Calendex.Booking.Factory

  alias Calendex.Booking.Grid
  alias Calendex.Booking.Openings

  test "span/1 is midnight UTC of the dates, 2 days either side" do
    dates = Date.range(~D[2026-12-07], ~D[2026-12-13], 1)

    assert Grid.span(dates) ==
             {~U[2026-12-05 00:00:00Z], ~U[2026-12-15 00:00:00Z]}
  end

  test "starts/3 keeps the given busy and the bookings free (.:V3)" do
    offering = seed()
    book(offering, first())
    openings = %Openings{offering: offering, zone: "Europe/Warsaw", now: DateTime.utc_now()}
    busy = [{DateTime.add(first(), 1, :hour), DateTime.add(first(), 2, :hour)}]

    starts = Grid.starts(openings, Date.range(day(), day(), 1), busy)
    assert length(starts) == 13
    refute first() in starts
  end
end
