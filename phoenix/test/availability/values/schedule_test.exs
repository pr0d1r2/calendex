defmodule Calendex.Availability.Values.ScheduleTest do
  use ExUnit.Case, async: true

  alias Calendex.Availability.Values.Schedule

  test "holds the zone, the weekly ranges and the overrides" do
    schedule = %Schedule{time_zone: "Europe/Warsaw", weekly: [], overrides: []}
    assert {schedule.time_zone, schedule.weekly, schedule.overrides} == {"Europe/Warsaw", [], []}
  end

  test "needs every field" do
    assert_raise ArgumentError, fn -> struct!(Schedule, time_zone: "Europe/Warsaw") end
  end
end
