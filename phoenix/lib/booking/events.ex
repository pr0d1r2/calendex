defmodule Calendex.Booking.Events do
  @moduledoc """
  Every committed change of a booking is announced as a `:telemetry`
  event, metadata `%{id: id}` (Rails' `ActiveSupport::Notifications`,
  booking README), so reminder can follow bookings without booking
  knowing reminder. Handlers run in the announcing process, after the
  commit, as Rails' subscribers do.
  """

  @names %{
    booked: [:calendex, :booking, :booked],
    rescheduled: [:calendex, :booking, :rescheduled],
    cancelled: [:calendex, :booking, :cancelled]
  }

  @typedoc "A change of a booking."
  @type kind :: :booked | :rescheduled | :cancelled

  @typedoc "The event name of each change."
  @type names :: %{
          booked: [:calendex | :booking | :booked, ...],
          rescheduled: [:calendex | :booking | :rescheduled, ...],
          cancelled: [:calendex | :booking | :cancelled, ...]
        }

  @doc "The telemetry event name of each change (Rails `Booking::EVENTS`)."
  @spec names() :: names()
  def names, do: @names

  @doc "Announces a committed change of the booking with that id."
  @spec announce(kind(), pos_integer()) :: :ok
  def announce(kind, id) do
    @names
    |> Map.fetch!(kind)
    |> :telemetry.execute(%{}, %{id: id})
  end
end
