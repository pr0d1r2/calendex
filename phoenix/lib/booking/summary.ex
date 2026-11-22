defmodule Calendex.Booking.Summary do
  @moduledoc """
  A booking as the other nodes see it (booking §I, booking README public
  API): times UTC (.:V4), `tz` the booker's zone, `created_at` when it
  was booked and `cancelled_at` nil while active (what the reminder
  needs, .:V8). A plain value, never the record behind it.
  """

  @enforce_keys [
    :id,
    :event_type_id,
    :start_at,
    :end_at,
    :name,
    :email,
    :tz,
    :created_at,
    :cancelled_at
  ]
  defstruct @enforce_keys

  @type t :: %__MODULE__{
          id: pos_integer(),
          event_type_id: pos_integer(),
          start_at: DateTime.t(),
          end_at: DateTime.t(),
          name: String.t(),
          email: String.t(),
          tz: String.t(),
          created_at: DateTime.t(),
          cancelled_at: DateTime.t() | nil
        }

  @doc "The summary of a bookings row."
  @spec from(map()) :: t()
  def from(booking), do: struct!(__MODULE__, Map.take(booking, @enforce_keys))

  @doc "Whether it is still on."
  @spec active?(t()) :: boolean()
  def active?(%__MODULE__{cancelled_at: cancelled_at}), do: is_nil(cancelled_at)
end
