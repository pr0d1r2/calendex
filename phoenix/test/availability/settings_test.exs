defmodule Calendex.Availability.SettingsTest do
  use ExUnit.Case, async: true

  alias Calendex.Availability.Settings

  test "reads the zone config/runtime.exs set from CALENDEX_TIME_ZONE, Europe/Warsaw by default" do
    assert Settings.time_zone() == "Europe/Warsaw"
  end

  test "is a zone the time zone database knows (an unknown one stops the boot)" do
    assert {:ok, _now} = DateTime.now(Settings.time_zone(), Tz.TimeZoneDatabase)
  end
end
