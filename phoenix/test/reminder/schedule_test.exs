defmodule Calendex.Reminder.ScheduleTest do
  # One reminder at start − 24 h (.:V8); none for a cancelled or late-made
  # booking (reminder:V1).
  use Calendex.DataCase, async: true
  use Oban.Testing, repo: Calendex.Repo

  import Calendex.Booking.Factory

  alias Calendex.Booking.Bookings
  alias Calendex.Reminder.ReminderJob
  alias Calendex.Reminder.Schedule

  setup do
    booking = book(seed(), first())
    %{booking: booking, send_at: DateTime.add(booking.start_at, -24, :hour)}
  end

  test "leads by 24 h (Rails LEAD)" do
    assert Schedule.lead() == 86_400
  end

  test "queues the reminder at start − 24 h with the SEQUENCE (.:V8)", %{
    booking: booking,
    send_at: send_at
  } do
    assert {:ok, _job} = Schedule.schedule(booking.id, DateTime.add(send_at, -7, :day))

    assert_enqueued(
      worker: ReminderJob,
      args: %{"id" => booking.id, "sequence" => 0},
      scheduled_at: send_at
    )
  end

  test "queues it for a booking made exactly 24 h before its start", %{
    booking: booking,
    send_at: send_at
  } do
    assert {:ok, _job} = Schedule.schedule(booking.id, send_at)
    assert_enqueued(worker: ReminderJob, scheduled_at: send_at)
  end

  test "queues nothing for a booking made less than 24 h before its start (reminder:V1)", %{
    booking: booking,
    send_at: send_at
  } do
    assert Schedule.schedule(booking.id, DateTime.add(send_at, 1, :second)) == :none
    refute_enqueued(worker: ReminderJob)
  end

  test "queues nothing for a cancelled booking (reminder:V1)", %{booking: booking} do
    Bookings.cancel(booking, DateTime.utc_now())
    assert Schedule.schedule(booking.id, DateTime.utc_now()) == :none
    refute_enqueued(worker: ReminderJob)
  end

  test "queues nothing for no booking" do
    assert Schedule.schedule(0, DateTime.utc_now()) == :none
    refute_enqueued(worker: ReminderJob)
  end
end
