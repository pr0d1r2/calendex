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

  describe "days/1 and lock_days/1 (root B8, booking B3)" do
    test "the lock is the same SQL in every build" do
      assert Bookings.lock_sql() ==
               "SELECT pg_advisory_xact_lock(hashtext('calendex:booking:' || $1::text))"
    end

    test "days are every UTC date a padded interval touches, ascending, each once" do
      late = {~U[2026-12-06 23:45:00Z], ~U[2026-12-08 00:15:00Z]}
      early = {~U[2026-12-06 08:00:00Z], ~U[2026-12-06 08:30:00Z]}

      assert Bookings.days([late, early]) == [~D[2026-12-06], ~D[2026-12-07], ~D[2026-12-08]]
    end

    test "an interval ending at midnight leaves the next date out" do
      assert Bookings.days([{~U[2026-12-07 23:30:00Z], ~U[2026-12-08 00:00:00Z]}]) ==
               [~D[2026-12-07]]
    end

    test "the transaction holds the lock of each date (pg_locks)", %{start: start} do
      day = DateTime.to_date(start)
      assert Bookings.lock_days([{start, DateTime.add(start, 30, :minute)}]) == [day]

      %{rows: [[key]]} =
        Repo.query!("SELECT hashtext($1)::bigint", ["calendex:booking:#{Date.to_iso8601(day)}"])

      %{rows: held} =
        Repo.query!("""
        SELECT (classid::bigint << 32) | objid::bigint FROM pg_locks
        WHERE locktype = 'advisory' AND pid = pg_backend_pid() AND objsubid = 1
        """)

      assert [key] in held
    end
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

  test "lock_active/1 holds an active row, refuses one cancelled since it was read (.:V9)", %{
    offering: offering,
    start: start
  } do
    booking = book(offering, start)
    assert %Record{id: id} = Bookings.lock_active(booking)
    assert id == booking.id
    Bookings.cancel(booking, ~U[2026-11-30 08:00:00.000000Z])
    assert Bookings.lock_active(booking) == nil
  end

  test "keep_event/3 keeps the event only while the booking is active (.:V6)", %{
    offering: offering,
    start: start
  } do
    booking = book(offering, start)
    assert Bookings.keep_event(booking, "ev1", "https://meet.google.com/x")

    assert %{google_event_id: "ev1", meet_url: "https://meet.google.com/x"} =
             Repo.get!(Record, booking.id)

    Bookings.cancel(booking, @cancelled)
    refute Bookings.keep_event(booking, "ev2", nil)
    assert %{google_event_id: "ev1"} = Repo.get!(Record, booking.id)
  end

  # booking B7: the move took SEQUENCE + 1 from the struct the request
  # read, so a move racing another wrote the same SEQUENCE twice (.:V7).
  test "lock_active/1 answers the row as locked, not as the caller read it (.:V7)", %{
    offering: offering,
    start: start
  } do
    booking = book(offering, start)

    booking
    |> Ecto.Changeset.change(sequence: 3)
    |> Repo.update!()

    assert %Record{sequence: 3} = Bookings.lock_active(booking)
  end
end
