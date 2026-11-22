defmodule Calendex.Booking.NoticeJob do
  @moduledoc """
  Brings the owner's calendar in line with a committed booking change,
  then mails booker and owner (.:V6, .:V7, booking:V3). Kinds:

  - `confirmation`: insert the event (Meet link), keep its id, then confirm;
  - `reschedule`: update the event, then mail the new time (SEQUENCE + 1);
  - `cancel`: delete the event, then mail METHOD:CANCEL.

  A calendar error retries: 5 attempts in all, `2^n` s after attempt `n`;
  after the fifth the mail goes anyway, without a Meet link, and the
  owner's copy says so (root V6). No calendar connected is no failure.
  Args `%{"id", "kind", "sealed"}`; the token travels sealed
  (`Calendex.Booking.Token`). A confirmation for a booking cancelled
  before the job ran sends nothing.
  """
  use Oban.Worker, queue: :booking_notice, max_attempts: 5

  alias Calendex.Booking.Bookings
  alias Calendex.Booking.CalendarSync
  alias Calendex.Booking.Record
  alias Calendex.Booking.Token
  alias Calendex.Booking.Views
  alias Calendex.Mail

  # Seconds to wait after attempt n: 2^n.
  @waits %{1 => 2, 2 => 4, 3 => 8, 4 => 16, 5 => 32}

  @kinds %{"confirmation" => :confirmation, "reschedule" => :reschedule, "cancel" => :cancel}

  @doc "The job for the booking with that id, of that kind, the raw token sealed."
  @spec job(pos_integer(), String.t(), String.t()) :: Oban.Job.changeset()
  def job(id, kind, token) when is_map_key(@kinds, kind) do
    new(%{"id" => id, "kind" => kind, "sealed" => Token.seal(token)})
  end

  @doc "Syncs the calendar, then mails; a calendar error retries until the last attempt."
  @impl Oban.Worker
  @spec perform(Oban.Job.t()) :: :ok | {:error, term()}
  def perform(%Oban.Job{args: %{"id" => id, "kind" => kind} = args} = job)
      when is_map_key(@kinds, kind) do
    id
    |> Bookings.find()
    |> run(kind, job, args)
  end

  def perform(%Oban.Job{args: args}) do
    raise "no notice kind in #{inspect(args)}"
  end

  @doc "Waits 2^n seconds after attempt n (2, 4, 8, 16)."
  @impl Oban.Worker
  @spec backoff(Oban.Job.t()) :: pos_integer()
  def backoff(%Oban.Job{attempt: attempt}), do: Map.fetch!(@waits, attempt)

  defp run(booking, kind, job, args) do
    case kind == "confirmation" and Record.cancelled?(booking) do
      true ->
        :ok

      false ->
        booking
        |> CalendarSync.sync(kind)
        |> settle(job, args)
    end
  end

  defp settle(:ok, _job, args), do: notify(args)

  defp settle({:error, error}, %Oban.Job{attempt: attempt, max_attempts: max}, args) do
    case attempt < max do
      true -> {:error, error}
      false -> notify(args)
    end
  end

  # Mails this job's kind for its booking as it now stands.
  defp notify(%{"id" => id, "kind" => kind} = args) do
    token = Token.unseal(args["sealed"])

    mail =
      id
      |> Bookings.find()
      |> Views.mail(token)

    @kinds
    |> Map.fetch!(kind)
    |> Mail.deliver(mail)
  end
end
