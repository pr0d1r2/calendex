defmodule Calendex.Availability.HoursTest do
  use Calendex.DataCase, async: true

  import Calendex.Availability.Factory

  alias Calendex.Availability.Hours
  alias Calendex.Availability.Values.Schedule
  alias Calendex.Availability.Values.Weekly

  setup do
    %{offering: offering(horizon_days: 1)}
  end

  test "takes today in the zone it is given, not UTC", %{offering: offering} do
    insert(:date_override, date: ~D[2026-12-01])
    insert(:date_override, date: ~D[2026-12-02])
    now = ~U[2026-12-01 20:00:00Z]

    # 1 Dec 20:00 UTC is 2 Dec 05:00 in Tokyo: the window is 2..3 Dec there.
    assert Enum.map(Hours.schedule(offering, "Asia/Tokyo", now).overrides, & &1.date) ==
             [~D[2026-12-02]]

    assert Enum.map(Hours.schedule(offering, "Europe/Warsaw", now).overrides, & &1.date) ==
             [~D[2026-12-01], ~D[2026-12-02]]
  end

  test "hands out the weekly ranges as wall-clock values", %{offering: offering} do
    insert(:rule)

    assert %Schedule{weekly: [%Weekly{weekday: 1, start_time: "09:00", end_time: "17:00"}]} =
             Hours.schedule(offering, "Europe/Warsaw", ~U[2026-12-01 12:00:00Z])
  end
end
