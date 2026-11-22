defmodule Calendex.Slots.ComputationTest do
  # One compute run (.:V3); the shared cases cover the rules, these the
  # shape of the inputs it accepts.
  use ExUnit.Case, async: true

  alias Calendex.Availability.Values.Schedule
  alias Calendex.Availability.Values.Weekly
  alias Calendex.Slots.Cases
  alias Calendex.Slots.Computation
  alias Calendex.Slots.Query

  @monday ~D[2026-01-05]

  setup do
    minutes = %{
      "duration_min" => 30,
      "buffer_before_min" => 0,
      "buffer_after_min" => 0,
      "min_notice_min" => 0,
      "horizon_days" => 60
    }

    weekly = [%Weekly{weekday: 1, start_time: "09:00", end_time: "10:00"}]

    query = %Query{
      offering: Cases.offering(minutes),
      schedule: %Schedule{time_zone: "Europe/Warsaw", weekly: weekly, overrides: []},
      busy: [],
      now: ~U[2026-01-01 00:00:00Z],
      range: Date.range(@monday, @monday),
      tz: "Europe/Warsaw"
    }

    %{query: query}
  end

  test "answers ascending UTC starts", %{query: query} do
    assert Computation.starts(query) == [~U[2026-01-05 08:00:00Z], ~U[2026-01-05 08:30:00Z]]
  end

  test "accepts busy pairs in any zone", %{query: query} do
    from = DateTime.new!(@monday, ~T[09:00:00], "Europe/Warsaw", Tz.TimeZoneDatabase)
    to = DateTime.new!(@monday, ~T[09:30:00], "Europe/Warsaw", Tz.TimeZoneDatabase)
    assert Computation.starts(%{query | busy: [{from, to}]}) == [~U[2026-01-05 08:30:00Z]]
  end

  test "answers nothing for a range past the horizon", %{query: query} do
    first = Date.add(@monday, 70)
    last = Date.add(@monday, 76)
    range = Date.range(first, last)
    assert Computation.starts(%{query | range: range}) == []
  end
end
