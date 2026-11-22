defmodule Calendex.Slots.Computation do
  @moduledoc """
  One `Calendex.Slots.compute/1` run (.:V3, .:V4). Candidates sit on a
  wall-clock grid in the owner's zone (`Calendex.Slots.Hours.candidates/3`);
  each becomes UTC (`Calendex.Slots.Hours.instant/3`), then min notice and
  busy are checked in UTC.
  """

  alias Calendex.Slots.Hours
  alias Calendex.Slots.Query

  # Owner dates looked at either side of the booker's range: zone offsets
  # differ by at most 26 hours.
  @span 2

  @doc "The free slot starts of `query`: UTC `DateTime`s, ascending, on the booker's dates."
  @spec starts(Query.t()) :: [DateTime.t()]
  def starts(%Query{schedule: schedule} = query) do
    hours = Hours.new(schedule)

    query
    |> dates(hours)
    |> Enum.flat_map(&day(query, hours, &1))
    |> Enum.filter(&asked?(query, &1))
  end

  # Owner dates from today to today + horizon (.:V3), near the range.
  defp dates(%Query{range: range, now: now, offering: offering}, hours) do
    today = Hours.today(hours, now)
    first = Enum.max([Date.add(range.first, -@span), today], Date)
    last = Enum.min([Date.add(range.last, @span), Date.add(today, offering.horizon_days)], Date)
    Date.range(first, last, 1)
  end

  defp day(%Query{offering: offering} = query, hours, date) do
    earliest = DateTime.add(query.now, offering.min_notice_min, :minute)

    hours
    |> Hours.candidates(date, offering.duration_min)
    |> Enum.map(&Hours.instant(hours, date, &1))
    |> Enum.filter(&free?(query, earliest, &1))
  end

  # Whether the start falls on a date of the range in the booker's zone.
  defp asked?(%Query{range: range, tz: tz}, start) do
    local =
      start
      |> DateTime.shift_zone!(tz, Tz.TimeZoneDatabase)
      |> DateTime.to_date()

    Date.compare(local, range.first) != :lt and Date.compare(local, range.last) != :gt
  end

  # nil: a wall-clock start the zone skips (.:V4).
  defp free?(_query, _earliest, nil), do: false

  defp free?(%Query{busy: busy, offering: offering}, earliest, start) do
    DateTime.compare(start, earliest) != :lt and
      not Enum.any?(busy, &overlap?(padded(offering, start), &1))
  end

  # The slot with its buffers, end exclusive.
  defp padded(offering, start) do
    length = offering.duration_min + offering.buffer_after_min

    {DateTime.add(start, -offering.buffer_before_min, :minute),
     DateTime.add(start, length, :minute)}
  end

  defp overlap?({from, to}, {busy_from, busy_to}) do
    DateTime.compare(from, busy_to) == :lt and DateTime.compare(busy_from, to) == :lt
  end
end
