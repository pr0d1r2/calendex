defmodule Calendex.Booking.CalendarSync do
  @moduledoc """
  The calendar half of `Calendex.Booking.NoticeJob` (.:V6, .:V7), run
  against the booking as it stands when the job runs:

  - confirmation inserts the event, keeps it on the job first
    (`Calendex.Booking.Turn`), then on the booking only while it is
    active (`Bookings.keep_event/3`); cancelled meanwhile, the event is
    deleted again and nothing is mailed (booking B8). A retry reuses the
    event its earlier attempt inserted, never inserting a second;
  - reschedule updates the event, skipped for a booking cancelled since;
  - cancel deletes it; one already gone (404, 410) is deleted (calendar
    V6).

  Answers `:synced` (mail next), `:skip` (nothing to mail: the booking
  was cancelled) or `{:error, error}` for the job to retry. No calendar
  connected is synced; a reply naming no event is an error (.:V6).
  """

  alias Calendex.Booking.Bookings
  alias Calendex.Booking.Record
  alias Calendex.Booking.Turn
  alias Calendex.Booking.Views
  alias Calendex.Calendar

  @typedoc "What the calendar step leaves the job to do."
  @type result :: :synced | :skip | {:error, Exception.t()}

  @doc "Brings the owner's calendar in line with the booking for that notice kind."
  @spec sync(Record.t(), String.t(), Oban.Job.t()) :: result()
  # A retry after a failed mail finds the event already kept (B4).
  def sync(%Record{google_event_id: id}, "confirmation", _job) when is_binary(id), do: :synced

  def sync(%Record{} = booking, "confirmation", job) do
    with {:ok, event} <- inserted(booking, job) do
      keep(booking, event)
    end
  end

  def sync(%Record{cancelled_at: %DateTime{}}, "reschedule", _job), do: :skip
  def sync(%Record{google_event_id: nil}, _kind, _job), do: :synced

  def sync(%Record{google_event_id: id} = booking, "reschedule", _job) do
    case Calendar.update_event(id, Views.invite(booking)) do
      {:ok, _event} -> :synced
      {:error, error} -> {:error, error}
    end
  end

  def sync(%Record{google_event_id: id}, "cancel", _job), do: deleted(id, :synced)

  # The event an earlier attempt inserted, else a new one for an active
  # booking, kept on the job before anything else; nil when none is.
  defp inserted(booking, job) do
    case {Turn.step(job, "event"), Record.cancelled?(booking)} do
      {%{"id" => id} = kept, _cancelled} -> {:ok, {id, kept["meet"]}}
      {nil, true} -> {:ok, nil}
      {nil, false} -> insert(booking, job)
    end
  end

  defp insert(booking, job) do
    booking
    |> Views.invite()
    |> Calendar.insert_event()
    |> remember(job)
  end

  defp remember({:ok, nil}, _job), do: {:ok, nil}

  defp remember({:ok, event}, job) do
    Turn.done(job, "event", %{"id" => event.id, "meet" => event.meet_url})
    {:ok, {event.id, event.meet_url}}
  end

  defp remember({:error, error}, _job), do: {:error, error}

  defp keep(booking, nil) do
    case Record.cancelled?(booking) do
      true -> :skip
      false -> :synced
    end
  end

  defp keep(booking, {id, meet_url}) do
    case Bookings.keep_event(booking, id, meet_url) do
      true -> :synced
      false -> deleted(id, :skip)
    end
  end

  defp deleted(id, done) do
    case Calendar.delete_event(id) do
      :ok -> done
      {:error, error} -> {:error, error}
    end
  end
end
