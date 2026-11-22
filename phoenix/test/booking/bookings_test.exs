defmodule Calendex.Booking.BookingsTest do
  use Calendex.DataCase, async: true

  import Calendex.Booking.Factory

  alias Calendex.Booking.Bookings
  alias Calendex.Booking.Record

  @cancelled ~U[2026-11-30 08:00:00.000000Z]

  setup do
    offering = Calendex.Availability.Factory.offering(slug: "intro-30")
    %{offering: offering, start: first()}
  end

  describe "with_token/1 and find/1" do
    test "find the booking of a raw token or an id", %{offering: offering, start: start} do
      booking = book(offering, start, token: "secret")
      assert Bookings.with_token("secret").id == booking.id
      assert Bookings.find(booking.id).id == booking.id
    end

    test "answer nil for anything else" do
      assert Bookings.with_token("unknown") == nil
      assert Bookings.with_token(nil) == nil
      assert Bookings.find(0) == nil
      assert Bookings.find("1") == nil
    end
  end

  test "padded/1 widens the times by the buffers" do
    booking = %Record{
      start_at: ~U[2026-12-07 08:00:00Z],
      end_at: ~U[2026-12-07 08:30:00Z],
      buffer_before: 10,
      buffer_after: 5
    }

    assert Bookings.padded(booking) == {~U[2026-12-07 07:50:00Z], ~U[2026-12-07 08:35:00Z]}
  end

  describe "near/3" do
    test "pads the active bookings around the range, but the one excepted", %{
      offering: offering,
      start: start
    } do
      kept = book(offering, start)
      skipped = book(offering, DateTime.add(start, 60, :minute))
      book(offering, DateTime.add(start, 120, :minute), cancelled_at: @cancelled)
      book(offering, DateTime.add(start, 3, :day))
      to = DateTime.add(start, 1, :day)

      assert Bookings.near(start, to, skipped.id) == [Bookings.padded(kept)]
    end
  end

  test "starting/2 lists active bookings starting in the range, by start", %{
    offering: offering,
    start: start
  } do
    later = book(offering, DateTime.add(start, 60, :minute))
    early = book(offering, start)
    book(offering, DateTime.add(start, 120, :minute), cancelled_at: @cancelled)
    book(offering, DateTime.add(start, 1, :day))

    ids =
      start
      |> Bookings.starting(DateTime.add(start, 1, :day))
      |> Enum.map(& &1.id)

    assert ids == [early.id, later.id]
  end

  test "ending_since/2 lists bookings ending then or later, cancelled too, by start", %{
    offering: offering,
    start: start
  } do
    book(offering, DateTime.add(start, -60, :minute))
    cancelled = book(offering, DateTime.add(start, 60, :minute), cancelled_at: @cancelled)
    early = book(offering, start)

    ids =
      start
      |> Bookings.ending_since(500)
      |> Enum.map(& &1.id)

    assert ids == [early.id, cancelled.id]
    assert length(Bookings.ending_since(start, 1)) == 1
  end

  test "cancel/2 is true once, then false", %{offering: offering, start: start} do
    booking = book(offering, start)
    now = ~U[2026-11-30 08:00:00.000000Z]
    assert Bookings.cancel(booking, now)
    refute Bookings.cancel(booking, now)
    assert Repo.get!(Record, booking.id).cancelled_at == now
  end
end
