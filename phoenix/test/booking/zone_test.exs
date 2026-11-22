defmodule Calendex.Booking.ZoneTest do
  use ExUnit.Case, async: true

  alias Calendex.Booking.Zone

  test "names a known zone, Area/City or UTC" do
    assert Zone.name("Europe/Warsaw") == "Europe/Warsaw"
    assert Zone.name("UTC") == "UTC"
  end

  test "is nil for anything else" do
    assert Zone.name("Mars/Olympus") == nil
    assert Zone.name("") == nil
    assert Zone.name(nil) == nil
  end

  test "shows a UTC moment on the zone's wall clock" do
    local = Zone.local(~U[2026-12-07 08:00:00Z], "Europe/Warsaw")
    assert {local.hour, local.time_zone} == {9, "Europe/Warsaw"}
  end

  test "takes today in the zone" do
    assert Zone.today(~U[2026-12-06 23:30:00Z], "Europe/Warsaw") == ~D[2026-12-07]
    assert Zone.today(~U[2026-12-06 23:30:00Z], "UTC") == ~D[2026-12-06]
  end
end
