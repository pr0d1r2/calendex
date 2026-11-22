defmodule Calendex.Availability.Values.WeeklyTest do
  use ExUnit.Case, async: true

  alias Calendex.Availability.Values.Weekly

  test "holds a weekday, 0 Sunday .. 6 Saturday, and HH:MM ends" do
    weekly = %Weekly{weekday: 0, start_time: "09:00", end_time: "17:00"}
    assert {weekly.weekday, weekly.start_time, weekly.end_time} == {0, "09:00", "17:00"}
  end

  test "needs every field" do
    assert_raise ArgumentError, fn -> struct!(Weekly, weekday: 1) end
  end
end
