defmodule Calendex.Booking.CalendarSyncTest do
  use Calendex.DataCase, async: true

  import Calendex.Booking.Factory

  alias Calendex.Booking.Bookings
  alias Calendex.Booking.CalendarSync
  alias Calendex.Booking.Record
  alias Calendex.Calendar.Google

  @events "/calendar/v3/calendars/primary/events"

  # A job never queued: nothing it inserts is kept on it.
  @job %Oban.Job{id: nil, meta: %{}}

  setup do
    %{booking: book(Calendex.Availability.Factory.offering(), first())}
  end

  defp cancelled(booking) do
    Bookings.cancel(booking, DateTime.utc_now())
    Repo.get!(Record, booking.id)
  end

  test "asks nothing and is synced without a connected calendar", %{booking: booking} do
    assert CalendarSync.sync(booking, "confirmation", @job) == :synced
    assert CalendarSync.sync(%{booking | google_event_id: "ev1"}, "reschedule", @job) == :synced
    assert CalendarSync.sync(%{booking | google_event_id: "ev1"}, "cancel", @job) == :synced
  end

  test "skips a cancelled booking's confirmation and move (.:V6)", %{booking: booking} do
    booking = cancelled(booking)
    assert CalendarSync.sync(booking, "confirmation", @job) == :skip
    assert CalendarSync.sync(%{booking | google_event_id: "ev1"}, "reschedule", @job) == :skip
  end

  describe "with a connected calendar" do
    setup do
      Calendex.Calendar.Factory.insert(:calendar_credential)
      %{bypass: Google.open()}
    end

    test "confirmation inserts and keeps the event (.:V6)", %{booking: booking, bypass: bypass} do
      Bypass.expect_once(bypass, "POST", @events, &Google.reply(&1, "event"))
      assert CalendarSync.sync(booking, "confirmation", @job) == :synced
      assert %{google_event_id: "fakeevent0000000000000000"} = Repo.get!(Record, booking.id)
    end

    test "a confirmation finding the event kept asks nothing (booking B4)", %{booking: booking} do
      assert CalendarSync.sync(%{booking | google_event_id: "ev1"}, "confirmation", @job) ==
               :synced
    end

    test "answers a failed insert", %{booking: booking, bypass: bypass} do
      Bypass.expect_once(bypass, "POST", @events, &Google.reply(&1, "error-500", 500))

      assert {:error, %Calendex.Calendar.Error{}} =
               CalendarSync.sync(booking, "confirmation", @job)
    end

    test "reschedule and cancel touch nothing without a stored event", %{booking: booking} do
      assert CalendarSync.sync(booking, "reschedule", @job) == :synced
      assert CalendarSync.sync(booking, "cancel", @job) == :synced
    end

    test "answers a failed move and a failed delete", %{booking: booking, bypass: bypass} do
      Bypass.expect_once(bypass, "PATCH", @events <> "/ev1", &Google.reply(&1, "error-500", 500))
      Bypass.expect_once(bypass, "DELETE", @events <> "/ev1", &Google.reply(&1, "error-500", 500))
      booking = %{booking | google_event_id: "ev1"}
      assert {:error, _error} = CalendarSync.sync(booking, "reschedule", @job)
      assert {:error, _error} = CalendarSync.sync(booking, "cancel", @job)
    end
  end
end
