defmodule Calendex.Slots.HoursTest do
  # The owner's hours as wall-clock minutes (.:V3) and their DST mapping to
  # UTC (.:V4).
  use ExUnit.Case, async: true

  alias Calendex.Availability.Values.Override
  alias Calendex.Availability.Values.Schedule
  alias Calendex.Availability.Values.Weekly
  alias Calendex.Slots.Hours
  alias Calendex.Slots.Span

  @monday ~D[2026-01-05]

  setup do
    overrides = [
      %Override{date: @monday, start_time: "11:00", end_time: "13:30", kind: :add},
      %Override{date: @monday, start_time: "15:00", end_time: "16:00", kind: :add},
      %Override{date: @monday, start_time: "10:00", end_time: "10:30", kind: :remove}
    ]

    weekly = [
      %Weekly{weekday: 1, start_time: "09:00", end_time: "12:00"},
      %Weekly{weekday: 0, start_time: "10:00", end_time: "11:00"}
    ]

    %{
      hours:
        Hours.new(%Schedule{time_zone: "Europe/Warsaw", weekly: weekly, overrides: overrides})
    }
  end

  test "takes today in the owner zone", %{hours: hours} do
    assert Hours.today(hours, ~U[2026-01-04 23:30:00Z]) == @monday
  end

  test "merges overlapping open ranges and keeps apart ones", %{hours: hours} do
    assert Hours.spans(hours, @monday) == [%Span{from: 540, to: 810}, %Span{from: 900, to: 960}]
  end

  test "has no open ranges on a closed date", %{hours: hours} do
    assert Hours.spans(hours, Date.add(@monday, 1)) == []
  end

  test "reads Elixir's Sunday 7 as weekday 0", %{hours: hours} do
    assert Hours.spans(hours, ~D[2026-01-04]) == [%Span{from: 600, to: 660}]
  end

  test "places candidates on each open range grid, minus removed ones", %{hours: hours} do
    assert Hours.candidates(hours, @monday, 60) == [540, 660, 720, 900]
  end

  test "maps a plain wall-clock minute to UTC", %{hours: hours} do
    assert Hours.instant(hours, @monday, 540) == ~U[2026-01-05 08:00:00Z]
  end

  test "skips a nonexistent wall-clock minute", %{hours: hours} do
    assert Hours.instant(hours, ~D[2026-03-29], 150) == nil
  end

  test "takes the first occurrence of a repeated wall-clock minute", %{hours: hours} do
    assert Hours.instant(hours, ~D[2026-10-25], 150) == ~U[2026-10-25 00:30:00Z]
  end
end
