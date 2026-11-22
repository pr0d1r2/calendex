defmodule Calendex.Slots.Hours do
  @moduledoc """
  The owner's hours from a `Calendex.Availability.Values.Schedule` (.:V3)
  as minutes of the local day in the owner's zone. Wall-clock arithmetic
  stays here; only `instant/3` turns a wall-clock time into UTC (.:V4).
  """

  alias Calendex.Availability.Values.Schedule
  alias Calendex.Slots.Span

  @enforce_keys [:zone, :weekly, :overrides]
  defstruct @enforce_keys

  @type t :: %__MODULE__{zone: String.t(), weekly: map(), overrides: map()}

  @doc "The Hours of `schedule`."
  @spec new(Schedule.t()) :: t()
  def new(%Schedule{time_zone: zone, weekly: weekly, overrides: overrides}) do
    %__MODULE__{
      zone: zone,
      weekly: Enum.group_by(weekly, & &1.weekday),
      overrides: Enum.group_by(overrides, &{&1.date, &1.kind})
    }
  end

  @doc "The owner's local date at `now`."
  @spec today(t(), DateTime.t()) :: Date.t()
  def today(%__MODULE__{zone: zone}, now) do
    now
    |> DateTime.shift_zone!(zone, Tz.TimeZoneDatabase)
    |> DateTime.to_date()
  end

  @doc """
  The wall-clock slot starts of `date`, in minutes: on the grid of each
  open Span, minus every one a removed override overlaps.
  """
  @spec candidates(t(), Date.t(), pos_integer()) :: [non_neg_integer()]
  def candidates(hours, date, length) do
    closed = removed(hours, date)

    hours
    |> spans(date)
    |> Enum.flat_map(&Span.grid(&1, length))
    |> Enum.reject(&closed?(closed, &1, length))
  end

  @doc """
  The open Spans of `date`, ascending: its weekday's ranges and its added
  overrides, overlapping or touching ones merged into one. Elixir counts
  Sunday 7; the weekly ranges count it 0.
  """
  @spec spans(t(), Date.t()) :: [Span.t()]
  def spans(%__MODULE__{weekly: weekly} = hours, date) do
    weekday = rem(Date.day_of_week(date), 7)
    ranges = Map.get(weekly, weekday, []) ++ overrides(hours, date, :add)

    ranges
    |> Enum.map(&Span.of/1)
    |> Enum.sort_by(& &1.from)
    |> Enum.reduce([], &merge/2)
    |> Enum.reverse()
  end

  @doc """
  The UTC instant of the wall-clock `minute` on `date`: nil when the zone
  skips it (spring-forward), the first occurrence, the larger offset, when
  it repeats (fall-back).
  """
  @spec instant(t(), Date.t(), non_neg_integer()) :: DateTime.t() | nil
  def instant(%__MODULE__{zone: zone}, date, minute) do
    wall =
      date
      |> NaiveDateTime.new!(~T[00:00:00])
      |> NaiveDateTime.add(minute * 60)

    wall
    |> DateTime.from_naive(zone, Tz.TimeZoneDatabase)
    |> utc()
  end

  defp utc({:ok, time}), do: DateTime.shift_zone!(time, "Etc/UTC")
  defp utc({:ambiguous, first, _second}), do: DateTime.shift_zone!(first, "Etc/UTC")
  defp utc({:gap, _before, _after}), do: nil

  defp overrides(%__MODULE__{overrides: overrides}, date, kind) do
    Map.get(overrides, {date, kind}, [])
  end

  defp removed(hours, date) do
    hours
    |> overrides(date, :remove)
    |> Enum.map(&Span.of/1)
  end

  defp closed?(closed, minute, length) do
    Enum.any?(closed, &Span.overlaps?(&1, minute, minute + length))
  end

  # Spans arrive by start; the merged list is kept newest first.
  defp merge(span, [last | rest] = merged) do
    case Span.reaches?(last, span) do
      true -> [Span.join(last, span) | rest]
      false -> [span | merged]
    end
  end

  defp merge(span, []), do: [span]
end
