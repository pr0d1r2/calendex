defmodule Calendex.Booking.Zone do
  @moduledoc """
  The booker's zone of root §I `tz`: an IANA name (`Area/City`, or `UTC`)
  the `tz` package knows (booking README).
  """

  @doc "The name when it names a known zone, else nil."
  @spec name(term()) :: String.t() | nil
  def name(value) when is_binary(value) and value != "" do
    case DateTime.now(value, Tz.TimeZoneDatabase) do
      {:ok, _now} -> value
      {:error, _reason} -> nil
    end
  end

  def name(_value), do: nil

  @doc "A UTC moment on the wall clock of the zone."
  @spec local(DateTime.t(), String.t()) :: DateTime.t()
  def local(moment, zone), do: DateTime.shift_zone!(moment, zone, Tz.TimeZoneDatabase)

  @doc "Today's date in the zone at `now`."
  @spec today(DateTime.t(), String.t()) :: Date.t()
  def today(now, zone) do
    now
    |> local(zone)
    |> DateTime.to_date()
  end
end
