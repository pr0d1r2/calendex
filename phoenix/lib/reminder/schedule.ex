defmodule Calendex.Reminder.Schedule do
  @moduledoc """
  Queues a booking's reminder at start − 24 h (.:V8), or nothing for no
  booking, a cancelled one, or one whose start − 24 h is already past
  (reminder:V1). `Calendex.Reminder` delegates here.
  """

  alias Calendex.Booking
  alias Calendex.Reminder.ReminderJob

  @lead 24 * 60 * 60

  @typedoc "The queued job (an earlier one of that SEQUENCE kept), `:none`, or what Oban refused."
  @type result :: {:ok, Oban.Job.t()} | :none | {:error, term()}

  @doc "See `Calendex.Reminder.lead/0`."
  @spec lead() :: 86_400
  def lead, do: @lead

  @doc "See `Calendex.Reminder.schedule/2`."
  @spec schedule(term(), DateTime.t()) :: result()
  def schedule(id, now) do
    with %{start_at: start_at} = booking <- Booking.find(id),
         true <- Booking.active?(booking),
         send_at = DateTime.add(start_at, -@lead, :second),
         false <- DateTime.before?(send_at, now) do
      id
      |> Booking.mail()
      |> ReminderJob.job(send_at)
      |> Oban.insert()
    else
      _skipped -> :none
    end
  end
end
