defmodule Calendex.Mail.Booking do
  @moduledoc """
  A booking as mail sees it (mail §I). Mail depends on no node
  (phoenix/lib C1), so booking and reminder build this value from their
  own records. Times are UTC (.:V4); `time_zone` is the booker's, in which
  the mail shows them. `url` (the booker's `/b/:token` page) and
  `meet_url` may be nil: the raw token exists only while the booker's
  request runs (.:V9), and the Meet link only once the calendar insert
  succeeded (.:V6). `sequence` is the .ics SEQUENCE (.:V7).
  """

  @enforce_keys [:id, :title, :start_at, :end_at, :name, :email, :time_zone]
  defstruct @enforce_keys ++ [url: nil, meet_url: nil, sequence: 0]

  @type t :: %__MODULE__{
          id: integer() | String.t(),
          title: String.t(),
          start_at: DateTime.t(),
          end_at: DateTime.t(),
          name: String.t(),
          email: String.t(),
          time_zone: String.t(),
          url: String.t() | nil,
          meet_url: String.t() | nil,
          sequence: non_neg_integer()
        }

  @doc "Start in the booker's zone (.:V4)."
  @spec local_start(t()) :: DateTime.t()
  def local_start(%__MODULE__{start_at: start_at, time_zone: zone}), do: local(start_at, zone)

  @doc "End in the booker's zone (.:V4)."
  @spec local_end(t()) :: DateTime.t()
  def local_end(%__MODULE__{end_at: end_at, time_zone: zone}), do: local(end_at, zone)

  defp local(time, zone), do: DateTime.shift_zone!(time, zone, Tz.TimeZoneDatabase)
end
