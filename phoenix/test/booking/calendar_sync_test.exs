defmodule Calendex.Booking.CalendarSyncTest do
  use Calendex.DataCase, async: true

  import Calendex.Booking.Factory

  alias Calendex.Booking.CalendarSync
  alias Calendex.Booking.Record
  alias Calendex.Calendar.Google

  @events "/calendar/v3/calendars/primary/events"

  setup do
    %{booking: book(Calendex.Availability.Factory.offering(), first())}
  end

  test "asks nothing and is :ok without a connected calendar", %{booking: booking} do
    assert CalendarSync.sync(booking, "confirmation") == :ok
    assert CalendarSync.sync(%{booking | google_event_id: "ev1"}, "reschedule") == :ok
    assert CalendarSync.sync(%{booking | google_event_id: "ev1"}, "cancel") == :ok
  end

  describe "with a connected calendar" do
    setup do
      Calendex.Calendar.Factory.insert(:calendar_credential)
      %{bypass: Google.open()}
    end

    test "confirmation inserts and keeps the event (.:V6)", %{booking: booking, bypass: bypass} do
      Bypass.expect_once(bypass, "POST", @events, &Google.reply(&1, "event"))
      assert CalendarSync.sync(booking, "confirmation") == :ok
      assert %{google_event_id: "fakeevent0000000000000000"} = Repo.get!(Record, booking.id)
    end

    test "answers a failed insert", %{booking: booking, bypass: bypass} do
      Bypass.expect_once(bypass, "POST", @events, &Google.reply(&1, "error-500", 500))
      assert {:error, %Calendex.Calendar.Error{}} = CalendarSync.sync(booking, "confirmation")
    end

    test "reschedule and cancel touch nothing without a stored event", %{booking: booking} do
      assert CalendarSync.sync(booking, "reschedule") == :ok
      assert CalendarSync.sync(booking, "cancel") == :ok
    end
  end
end
