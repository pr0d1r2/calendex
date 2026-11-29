defmodule Calendex.Booking.RecordTest do
  use Calendex.DataCase, async: true

  import Calendex.Booking.Factory

  alias Calendex.Booking.Record
  alias Calendex.Booking.Token

  @cancelled ~U[2026-11-30 08:00:00.000000Z]
  @fields %{name: "Ada", email: "ada@example.com", tz: "Europe/Warsaw", answers: %{}}

  setup do
    offering = Calendex.Availability.Factory.offering(slug: "intro-30")
    %{offering: offering, start: first()}
  end

  describe "book/3" do
    test "stores the slot's times, the fields and only the token's SHA-256 (.:V9)", %{
      offering: offering,
      start: start
    } do
      assert {:ok, booking, token} = Record.book(offering, start, @fields)
      assert String.length(token) == 43
      stored = Repo.get!(Record, booking.id)
      assert stored.token_sha256 == Token.digest(token)
      assert stored.start_at == start
      assert stored.end_at == DateTime.add(start, 30, :minute)
      assert {stored.name, stored.tz, stored.sequence} == {"Ada", "Europe/Warsaw", 0}
    end

    test "copies the event type's buffers", %{start: start} do
      offering =
        Calendex.Availability.Factory.offering(buffer_before_min: 10, buffer_after_min: 15)

      {:ok, booking, _token} = Record.book(offering, start, @fields)
      assert %{buffer_before: 10, buffer_after: 15} = Repo.get!(Record, booking.id)
    end

    test "is taken when an active booking overlaps (.:V2, booking:V1)", %{
      offering: offering,
      start: start
    } do
      book(offering, DateTime.add(start, 15, :minute))
      assert Record.book(offering, start, @fields) == {:error, :taken}
    end

    test "is taken when a buffer overlaps (.:V2)", %{start: start} do
      padded = Calendex.Availability.Factory.offering(buffer_after_min: 30)
      book(padded, DateTime.add(start, -60, :minute))
      plain = Calendex.Availability.Factory.offering()
      assert Record.book(plain, DateTime.add(start, -30, :minute), @fields) == {:error, :taken}
      assert {:ok, _booking, _token} = Record.book(plain, start, @fields)
    end

    test "ignores a cancelled booking (.:V2 WHERE cancelled_at IS NULL)", %{
      offering: offering,
      start: start
    } do
      book(offering, start, cancelled_at: @cancelled)
      assert {:ok, _booking, _token} = Record.book(offering, start, @fields)
    end

    test "raises on fields the request should have refused", %{offering: offering, start: start} do
      long = %{@fields | name: String.duplicate("a", 256)}
      assert_raise Ecto.InvalidChangesetError, fn -> Record.book(offering, start, long) end
    end
  end

  describe "token digest (.:V9: 64 hex, unique)" do
    setup %{offering: offering, start: start} do
      %{booking: book(offering, start)}
    end

    test "a digest not 64 characters is refused", %{booking: booking} do
      changeset =
        booking
        |> Ecto.Changeset.change(token_sha256: "abc")
        |> Record.checked()

      assert {"should be %{count} character(s)", _opts} = changeset.errors[:token_sha256]
    end

    test "a digest not hex is refused", %{booking: booking} do
      changeset =
        booking
        |> Ecto.Changeset.change(token_sha256: String.duplicate("g", 64))
        |> Record.checked()

      assert {"has invalid format", _opts} = changeset.errors[:token_sha256]
    end

    test "a duplicate digest is a unique error, not taken", %{
      offering: offering,
      booking: booking
    } do
      later = DateTime.add(booking.start_at, 2, :hour)
      times = Record.times(offering, later)

      {:error, changeset} =
        %Record{}
        |> Ecto.Changeset.change(
          Map.merge(times, %{
            event_type_id: offering.id,
            token_sha256: booking.token_sha256,
            name: "Ada",
            email: "ada@example.com",
            tz: "Europe/Warsaw"
          })
        )
        |> Record.checked()
        |> Repo.insert()

      assert {_message, [constraint: :unique, constraint_name: "index_bookings_on_token_sha256"]} =
               changeset.errors[:token_sha256]

      assert_raise Ecto.InvalidChangesetError, fn -> Record.taken(changeset) end
    end
  end

  test "times/2 is the offering's slot at that start", %{offering: offering, start: start} do
    assert Record.times(offering, start) == %{
             start_at: start,
             end_at: DateTime.add(start, 30, :minute),
             buffer_before: 0,
             buffer_after: 0
           }
  end

  test "cancelled?/1 and started?/2", %{offering: offering, start: start} do
    booking = book(offering, start)
    refute Record.cancelled?(booking)
    assert Record.cancelled?(%{booking | cancelled_at: @cancelled})
    refute Record.started?(booking, DateTime.add(start, -1, :second))
    assert Record.started?(booking, start)
  end

  describe "move/2" do
    test "keeps length and buffers, adds 1 to sequence (.:V7)", %{start: start} do
      offering = Calendex.Availability.Factory.offering(buffer_before_min: 5)
      booking = book(offering, start)
      later = DateTime.add(start, 2, :hour)

      assert {:ok, moved} = Record.move(booking, later)
      stored = Repo.get!(Record, moved.id)
      assert {stored.start_at, stored.end_at} == {later, DateTime.add(later, 30, :minute)}
      assert {stored.buffer_before, stored.sequence} == {5, 1}
    end

    test "is taken when the new time overlaps another booking (.:V2)", %{
      offering: offering,
      start: start
    } do
      booking = book(offering, start)
      book(offering, DateTime.add(start, 1, :hour), token: "other")
      assert Record.move(booking, DateTime.add(start, 1, :hour)) == {:error, :taken}
    end
  end

  test "put_event/3 keeps the event id and Meet link (.:V6)", %{offering: offering, start: start} do
    booking = book(offering, start)
    Record.put_event(booking, "ev1", "https://meet.google.com/x")

    assert %{google_event_id: "ev1", meet_url: "https://meet.google.com/x"} =
             Repo.get!(Record, booking.id)
  end
end
