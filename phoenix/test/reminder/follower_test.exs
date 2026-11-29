defmodule Calendex.Reminder.FollowerTest do
  # Reminder follows booking's changes (reminder §I) inside the write's
  # transaction: booked and rescheduled queue a reminder (.:V8,
  # reminder:V2), cancelled nothing. What Oban refuses reaches the write,
  # which rolls back (`Calendex.Booking.EventsTest`); it was logged after
  # the commit and the reminder lost (reminder B1).
  use Calendex.DataCase, async: true
  use Oban.Testing, repo: Calendex.Repo

  import Calendex.Booking.Factory

  alias Calendex.Booking.Bookings
  alias Calendex.Booking.Events
  alias Calendex.Reminder.Follower
  alias Calendex.Reminder.ReminderJob

  setup do
    %{booking: book(seed(), first())}
  end

  test "follows booked and rescheduled (Rails FOLLOWED)" do
    assert Follower.followed() == [:booked, :rescheduled]
  end

  test "follows from application start; again changes nothing" do
    assert Follower.follow() == :ok
    assert Follower.follow() == :ok
    assert Events.announce(:cancelled, 0) == :ok
  end

  test "schedules on booked (.:V8)", %{booking: booking} do
    assert {:ok, %Oban.Job{}} = Follower.changed(:booked, booking.id)

    assert_enqueued(
      worker: ReminderJob,
      args: %{"id" => booking.id, "sequence" => 0},
      scheduled_at: DateTime.add(booking.start_at, -24, :hour)
    )
  end

  test "schedules at the new start on rescheduled (reminder:V2)", %{booking: booking} do
    start_at = DateTime.add(booking.start_at, 2, :hour)

    booking
    |> change(start_at: start_at, end_at: DateTime.add(start_at, 30, :minute), sequence: 1)
    |> Repo.update!()

    assert {:ok, %Oban.Job{}} = Follower.changed(:rescheduled, booking.id)

    assert_enqueued(
      worker: ReminderJob,
      args: %{"id" => booking.id, "sequence" => 1},
      scheduled_at: DateTime.add(start_at, -24, :hour)
    )
  end

  test "schedules nothing on cancelled", %{booking: booking} do
    Bookings.cancel(booking, DateTime.utc_now())
    assert Follower.changed(:cancelled, booking.id) == :none
    assert Follower.changed(:booked, booking.id) == :none
    refute_enqueued(worker: ReminderJob)
  end
end
