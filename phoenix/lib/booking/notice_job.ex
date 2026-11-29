defmodule Calendex.Booking.NoticeJob do
  @moduledoc """
  Brings the owner's calendar in line with a committed booking change,
  then mails booker and owner (.:V6, .:V7, booking:V3). Kinds:

  - `confirmation`: insert the event (Meet link), keep its id while the
    booking is active, then confirm;
  - `reschedule`: update the event, then mail the new time (SEQUENCE + 1);
  - `cancel`: delete the event, then mail METHOD:CANCEL.

  The jobs of one booking run one at a time, in the order queued: a job
  with an earlier one unfinished snoozes 1 s (`Calendex.Booking.Turn`).
  The calendar step is `Calendex.Booking.CalendarSync`; once it is done
  the job's stored meta says so, and a retry (a failed mail) only mails.
  A calendar error retries: 5 attempts in all, `2^n` s after attempt
  `n`; after the fifth the mail goes anyway, without a Meet link, and
  the owner's copy says so (root V6), a malformed reply included. No
  calendar connected is no failure. A confirmation or move of a booking
  cancelled by the time it runs sends nothing: the cancel's mail follows.
  Args `%{"id", "kind", "sealed"}`; the token travels sealed
  (`Calendex.Booking.Token`).
  """
  use Oban.Worker, queue: :booking_notice, max_attempts: 5

  alias Calendex.Booking.Bookings
  alias Calendex.Booking.CalendarSync
  alias Calendex.Booking.Token
  alias Calendex.Booking.Turn
  alias Calendex.Booking.Views
  alias Calendex.Mail

  # Seconds to wait after attempt n: 2^n.
  @waits %{1 => 2, 2 => 4, 3 => 8, 4 => 16, 5 => 32}

  # Seconds a job waits for the earlier job of its booking to finish.
  @snooze 1

  @kinds %{"confirmation" => :confirmation, "reschedule" => :reschedule, "cancel" => :cancel}

  @doc "The job for the booking with that id, of that kind, the raw token sealed."
  @spec job(pos_integer(), String.t(), String.t()) :: Oban.Job.changeset()
  def job(id, kind, token) when is_map_key(@kinds, kind) do
    new(%{"id" => id, "kind" => kind, "sealed" => Token.seal(token)})
  end

  @doc """
  Waits its turn, syncs the calendar, then mails; a calendar error
  retries until the last attempt.
  """
  @impl Oban.Worker
  @spec perform(Oban.Job.t()) :: :ok | {:error, term()} | {:snooze, pos_integer()}
  def perform(%Oban.Job{args: %{"id" => id, "kind" => kind}} = job)
      when is_map_key(@kinds, kind) do
    case Turn.ahead?(job) do
      true ->
        {:snooze, @snooze}

      false ->
        id
        |> Bookings.find()
        |> run(kind, job)
    end
  end

  def perform(%Oban.Job{args: args}) do
    raise "no notice kind in #{inspect(args)}"
  end

  @doc "Waits 2^n seconds after attempt n (2, 4, 8, 16)."
  @impl Oban.Worker
  @spec backoff(Oban.Job.t()) :: pos_integer()
  def backoff(%Oban.Job{attempt: attempt}), do: Map.fetch!(@waits, attempt)

  defp run(booking, kind, job) do
    case Turn.done?(job, "synced") do
      true ->
        notify(job)

      false ->
        booking
        |> CalendarSync.sync(kind, job)
        |> settle(job)
    end
  end

  defp settle(:synced, job) do
    Turn.done(job, "synced", true)
    notify(job)
  end

  defp settle(:skip, _job), do: :ok

  defp settle({:error, error}, %Oban.Job{attempt: attempt, max_attempts: max} = job) do
    case attempt < max do
      true -> {:error, error}
      false -> notify(job)
    end
  end

  # Mails this job's kind for its booking as it now stands.
  defp notify(%Oban.Job{args: %{"id" => id, "kind" => kind} = args}) do
    id
    |> Bookings.find()
    |> mail(kind, args["sealed"])
  end

  # A confirmation or move of a booking cancelled since (`cancelled_at`
  # a DateTime, not nil) sends nothing.
  defp mail(%{cancelled_at: %{}}, kind, _sealed) when kind != "cancel", do: :ok

  defp mail(booking, kind, sealed) do
    mail = Views.mail(booking, Token.unseal(sealed))

    @kinds
    |> Map.fetch!(kind)
    |> Mail.deliver(mail)
  end
end
