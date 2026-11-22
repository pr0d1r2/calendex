defmodule Calendex.Booking.Grid do
  @moduledoc """
  The slot computation of `Calendex.Booking.Openings` (.:V3): the
  owner's hours from availability and active bookings padded by their
  own buffers (the range of the exclusion constraint, .:V2), plus
  whatever busy the caller brings (Google's), through
  `Calendex.Slots.compute/1`. `span/1` is the UTC range around the local
  dates that busy is asked for, wide enough for any zone and buffer.
  """

  alias Calendex.Availability
  alias Calendex.Booking.Bookings
  alias Calendex.Slots
  alias Calendex.Slots.Query

  @margin_days 2

  @doc """
  The free starts of `openings` (an `Openings`: offering, zone, now and
  the booking id counted free) on the local `dates`, `busy` kept free too.
  """
  @spec starts(map(), Date.Range.t(), [Bookings.interval()]) :: [DateTime.t()]
  def starts(openings, dates, busy) do
    {from, to} = span(dates)
    booked = Bookings.near(from, to, openings.except)
    schedule = Availability.rules(openings.offering, openings.now)

    Slots.compute(%Query{
      offering: openings.offering,
      schedule: schedule,
      busy: booked ++ busy,
      now: openings.now,
      range: dates,
      tz: openings.zone
    })
  end

  @doc "The UTC time range around the local dates: midnight UTC, 2 days either side."
  @spec span(Date.Range.t()) :: Bookings.interval()
  def span(dates) do
    from = DateTime.new!(dates.first, ~T[00:00:00])
    to = DateTime.new!(dates.last, ~T[00:00:00])
    {DateTime.add(from, -@margin_days, :day), DateTime.add(to, @margin_days, :day)}
  end
end
