defmodule Calendex.Reminder.FollowerTest do
  # Reminder follows booking's events (reminder §I): booked and
  # rescheduled queue a reminder (.:V8, reminder:V2), cancelled nothing.
  use Calendex.DataCase, async: true
  use Oban.Testing, repo: Calendex.Repo

  import Calendex.Booking.Factory
  import ExUnit.CaptureLog

  alias Calendex.Booking.Bookings
  alias Calendex.Reminder.Follower
  alias Calendex.Reminder.ReminderJob

  setup do
    %{booking: book(seed(), first())}
  end

  # Announces a booking event as booking does after its commit.
  defp announce(kind, booking) do
    Calendex.Booking.events()
    |> Map.fetch!(kind)
    |> :telemetry.execute(%{}, %{id: booking.id})
  end

  defp attached do
    [:calendex, :booking]
    |> :telemetry.list_handlers()
    |> Enum.count(&(&1.id == "calendex-reminder"))
  end

  test "follows booked and rescheduled (Rails FOLLOWED)" do
    assert Enum.sort(Follower.followed()) == [
             [:calendex, :booking, :booked],
             [:calendex, :booking, :rescheduled]
           ]
  end

  test "follows once, from application start; again changes nothing" do
    assert Follower.follow() == :ok
    assert attached() == 2
  end

  test "schedules on booked (.:V8)", %{booking: booking} do
    announce(:booked, booking)

    assert_enqueued(
      worker: ReminderJob,
      args: %{"id" => booking.id, "sequence" => 0},
      scheduled_at: DateTime.add(booking.start_at, -24, :hour)
    )
  end

  test "schedules at the new start on rescheduled (reminder:V2)", %{booking: booking} do
    start_at = DateTime.add(booking.start_at, 2, :hour)

    moved =
      booking
      |> change(start_at: start_at, end_at: DateTime.add(start_at, 30, :minute), sequence: 1)
      |> Repo.update!()

    announce(:rescheduled, moved)

    assert_enqueued(
      worker: ReminderJob,
      args: %{"id" => booking.id, "sequence" => 1},
      scheduled_at: DateTime.add(start_at, -24, :hour)
    )
  end

  test "schedules nothing on cancelled", %{booking: booking} do
    Bookings.cancel(booking, DateTime.utc_now())
    announce(:cancelled, booking)
    refute_enqueued(worker: ReminderJob)
  end

  test "logs an event it cannot read and stays attached" do
    log =
      capture_log(fn ->
        assert Follower.changed([:calendex, :booking, :booked], %{}, %{}, nil) == :ok
      end)

    assert log =~ "reminder not scheduled for %{}"
    assert attached() == 2
  end
end
