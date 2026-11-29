defmodule Calendex.Reminder.ReminderJob do
  @moduledoc """
  Mails the reminder to booker and owner at start − 24 h (.:V8), when the
  booking is still the one it was queued for: active (reminder:V1), not
  yet started (a job run late sends nothing, .:V8) and at the SEQUENCE it
  had then, which every reschedule raises, so a moved booking's old
  reminder sends nothing, even after a move away and back to the same
  start (reminder:V2). One job per booking and SEQUENCE: Oban `unique` on
  both args, in any state, forever (.:V8). Args `%{"id", "sequence"}`
  (Rails' positional `(id, sequence)`); queue `reminder` (phoenix C4);
  Oban's default retries, as Rails keeps its stack's default.
  """
  use Oban.Worker,
    queue: :reminder,
    unique: [keys: [:id, :sequence], period: :infinity, states: :all]

  alias Calendex.Booking
  alias Calendex.Mail

  @doc "The job for that booking's reminder at `send_at`, for its SEQUENCE now."
  @spec job(Mail.Booking.t(), DateTime.t()) :: Oban.Job.changeset()
  def job(%Mail.Booking{id: id, sequence: sequence}, send_at) do
    new(%{"id" => id, "sequence" => sequence}, scheduled_at: send_at)
  end

  @doc "Sends the reminder for the booking with that id, unless stale."
  @impl Oban.Worker
  @spec perform(Oban.Job.t()) :: :ok
  def perform(%Oban.Job{args: %{"id" => id, "sequence" => sequence}}) do
    case current(id, sequence) do
      nil -> :ok
      mail -> Mail.deliver(:reminder, mail)
    end
  end

  # The booking as mail sends it, if still active, not started and at
  # the queued SEQUENCE.
  defp current(id, sequence) do
    with %{} = booking <- Booking.find(id),
         true <- Booking.active?(booking),
         true <- DateTime.after?(booking.start_at, DateTime.utc_now()),
         %Mail.Booking{sequence: ^sequence} = mail <- Booking.mail(id) do
      mail
    else
      _stale -> nil
    end
  end
end
