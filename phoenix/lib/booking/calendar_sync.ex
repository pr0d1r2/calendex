defmodule Calendex.Booking.CalendarSync do
  @moduledoc """
  The calendar half of `Calendex.Booking.NoticeJob` (.:V6, .:V7):
  confirmation inserts the event and keeps its id and Meet link;
  reschedule updates and cancel deletes it, each only when an event id
  is stored. No calendar connected is no failure; a Google failure is
  `{:error, error}`, for the job to retry.
  """

  alias Calendex.Booking.Record
  alias Calendex.Booking.Views
  alias Calendex.Calendar

  @doc "Brings the owner's calendar in line with the booking for that notice kind."
  @spec sync(Record.t(), String.t()) :: :ok | {:error, Exception.t()}
  # A retry after a failed mail finds the event already inserted (B4).
  def sync(%Record{google_event_id: id}, "confirmation") when is_binary(id), do: :ok

  def sync(%Record{} = booking, "confirmation") do
    booking
    |> Views.invite()
    |> Calendar.insert_event()
    |> keep(booking)
  end

  def sync(%Record{google_event_id: nil}, _kind), do: :ok

  def sync(%Record{google_event_id: id} = booking, "reschedule") do
    invite = Views.invite(booking)

    case Calendar.update_event(id, invite) do
      {:ok, _event} -> :ok
      {:error, error} -> {:error, error}
    end
  end

  def sync(%Record{google_event_id: id}, "cancel"), do: Calendar.delete_event(id)

  defp keep({:ok, nil}, _booking), do: :ok

  defp keep({:ok, event}, booking) do
    Record.put_event(booking, event.id, event.meet_url)
    :ok
  end

  defp keep({:error, error}, _booking), do: {:error, error}
end
