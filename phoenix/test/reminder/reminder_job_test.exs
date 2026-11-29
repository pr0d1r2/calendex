defmodule Calendex.Reminder.ReminderJobTest do
  # The reminder mail at start − 24 h (.:V8); a stale job sends nothing
  # (reminder:V1, reminder:V2).
  use Calendex.DataCase, async: true
  use Oban.Testing, repo: Calendex.Repo

  import Calendex.Booking.Factory

  alias Calendex.Booking.Bookings
  alias Calendex.Reminder.ReminderJob

  setup do
    %{booking: book(seed(), first())}
  end

  defp queue(mail, send_at) do
    mail
    |> ReminderJob.job(send_at)
    |> Oban.insert()
  end

  defp run(id, sequence), do: perform_job(ReminderJob, %{"id" => id, "sequence" => sequence})

  # Recipient and subject of every mail sent so far, in order.
  defp sent(acc \\ []) do
    receive do
      {:email, %Swoosh.Email{to: [{_name, to}], subject: subject}} -> sent([{to, subject} | acc])
    after
      0 -> Enum.reverse(acc)
    end
  end

  test "runs on its own queue (phoenix C4), at the time given", %{booking: booking} do
    send_at = ~U[2026-12-06 08:00:00Z]

    changes =
      booking.id
      |> Calendex.Booking.mail()
      |> ReminderJob.job(send_at)
      |> Map.fetch!(:changes)

    assert changes.queue == "reminder"
    assert DateTime.compare(changes.scheduled_at, send_at) == :eq
    assert changes.args == %{"id" => booking.id, "sequence" => 0}
  end

  test "mails the reminder to booker and owner (.:V8)", %{booking: booking} do
    assert run(booking.id, 0) == :ok

    assert [
             {"booker@example.com", "Reminder" <> _booker},
             {"owner@example.com", "Reminder" <> _owner}
           ] =
             sent()
  end

  test "mails nothing for a booking cancelled since (reminder:V1)", %{booking: booking} do
    Bookings.cancel(booking, DateTime.utc_now())
    assert run(booking.id, 0) == :ok
    assert sent() == []
  end

  test "mails nothing for a booking rescheduled since (reminder:V2)", %{booking: booking} do
    booking
    |> change(sequence: 1)
    |> Repo.update!()

    assert run(booking.id, 0) == :ok
    assert sent() == []
  end

  # .:V8: a reminder whose start passed (a job run late, after an outage)
  # is no reminder.
  test "mails nothing once the start has passed (.:V8)", %{booking: booking} do
    past = ~U[2020-01-06 09:00:00Z]

    booking
    |> change(start_at: past, end_at: DateTime.add(past, 30, :minute))
    |> Repo.update!()

    assert run(booking.id, 0) == :ok
    assert sent() == []
  end

  # .:V8, booking B7: two racing moves queued two reminders of one SEQUENCE.
  test "queues one job per booking and SEQUENCE (.:V8)", %{booking: booking} do
    mail = Calendex.Booking.mail(booking.id)
    send_at = DateTime.add(booking.start_at, -24, :hour)
    assert {:ok, %{conflict?: false}} = queue(mail, send_at)
    assert {:ok, %{conflict?: true}} = queue(mail, send_at)
    assert {:ok, %{conflict?: false}} = queue(%{mail | sequence: 1}, send_at)
    assert length(all_enqueued(worker: ReminderJob)) == 2
  end

  test "mails nothing for no booking" do
    assert run(0, 0) == :ok
    assert sent() == []
  end
end
