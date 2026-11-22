defmodule Calendex.Booking.Web.Clock do
  @moduledoc """
  How the booker pages and the admin list write dates and times: Rails'
  `booking_day`, `booking_clock` and `booking_moment` formats, English
  names (one locale, as in Rails), on the wall clock of a zone (.:V4).
  """

  alias Calendex.Booking.Zone

  @doc ~s(A date as `"Monday 7 December 2026"`.)
  @spec day(Date.t()) :: String.t()
  def day(date), do: Calendar.strftime(date, "%A %-d %B %Y")

  @doc ~s(A local time as `"09:00"`.)
  @spec clock(DateTime.t()) :: String.t()
  def clock(moment), do: Calendar.strftime(moment, "%H:%M")

  @doc ~s(A UTC moment in the zone as `"Monday 7 December 2026, 09:00"`.)
  @spec moment(DateTime.t(), String.t()) :: String.t()
  def moment(moment, zone) do
    moment
    |> Zone.local(zone)
    |> Calendar.strftime("%A %-d %B %Y, %H:%M")
  end

  @doc ~s(A UTC span in the zone as `"Monday 7 December 2026, 09:00-09:30"`.)
  @spec span(DateTime.t(), DateTime.t(), String.t()) :: String.t()
  def span(start_at, end_at, zone) do
    finish =
      end_at
      |> Zone.local(zone)
      |> clock()

    moment(start_at, zone) <> "-" <> finish
  end
end
