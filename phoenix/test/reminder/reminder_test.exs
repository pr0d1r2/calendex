defmodule Calendex.ReminderTest do
  # The reminder node's public API (reminder §I), end to end through
  # booking's events: one reminder at start − 24 h to booker and owner
  # (.:V8), none after a cancel (reminder:V1), one after a reschedule
  # (reminder:V2).
  use Calendex.DataCase, async: true
  use Oban.Testing, repo: Calendex.Repo

  import Calendex.Booking.Factory

  alias Calendex.Booking.Bookings
  alias Calendex.HubGraph
  alias Calendex.Reminder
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

  # Moves the booking `hours` on, as booking's reschedule does (SEQUENCE + 1).
  defp move(booking, hours) do
    start_at = DateTime.add(booking.start_at, hours, :hour)

    booking
    |> change(
      start_at: start_at,
      end_at: DateTime.add(start_at, 30, :minute),
      sequence: booking.sequence + 1
    )
    |> Repo.update!()
  end

  # Runs every queued reminder, however far ahead: the recipients, in order.
  defp run_due do
    Oban.drain_queue(queue: :reminder, with_scheduled: true)
    mails()
  end

  defp mails(acc \\ []) do
    receive do
      {:email, %Swoosh.Email{to: [{_name, to}]}} -> mails([to | acc])
    after
      0 -> Enum.reverse(acc)
    end
  end

  test "boundary deps are the hub graph's (phoenix/lib V1)" do
    assert HubGraph.boundary_deps(Calendex.Reminder) == HubGraph.hub_deps("reminder")
  end

  test "leads by 24 h, follows booked and rescheduled (Rails LEAD, FOLLOWED)" do
    assert Reminder.lead() == 86_400
    assert length(Reminder.followed()) == 2
    assert Reminder.follow() == :ok
  end

  test "schedules a booking's reminder (.:V8)", %{booking: booking} do
    send_at = DateTime.add(booking.start_at, -24, :hour)
    assert {:ok, _job} = Reminder.schedule(booking.id, DateTime.add(send_at, -1, :day))
    assert Reminder.schedule(booking.id, DateTime.add(send_at, 1, :second)) == :none
    assert_enqueued(worker: ReminderJob, scheduled_at: send_at)
  end

  test "mails booker and owner once (.:V8)", %{booking: booking} do
    announce(:booked, booking)
    assert run_due() == ["booker@example.com", "owner@example.com"]
  end

  test "mails once after a reschedule, the old reminder void (reminder:V2)", %{
    booking: booking
  } do
    announce(:booked, booking)
    announce(:rescheduled, move(booking, 2))
    assert run_due() == ["booker@example.com", "owner@example.com"]
  end

  test "mails once after a move away and back to the same start (reminder:V2)", %{
    booking: booking
  } do
    announce(:booked, booking)
    moved = move(booking, 2)
    announce(:rescheduled, moved)
    announce(:rescheduled, move(moved, -2))
    assert run_due() == ["booker@example.com", "owner@example.com"]
  end

  test "mails nothing after a cancel (reminder:V1)", %{booking: booking} do
    announce(:booked, booking)
    Bookings.cancel(booking, DateTime.utc_now())
    announce(:cancelled, booking)
    assert run_due() == []
  end

  test "mails nothing when booked or moved less than 24 h ahead (reminder:V1)", %{
    booking: booking
  } do
    send_at = DateTime.add(booking.start_at, -24, :hour)
    assert Reminder.schedule(booking.id, DateTime.add(send_at, 1, :hour)) == :none
    assert run_due() == []
  end
end
