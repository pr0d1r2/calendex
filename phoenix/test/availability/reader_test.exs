defmodule Calendex.Availability.ReaderTest do
  use Calendex.DataCase, async: true

  import Calendex.Availability.Factory

  alias Calendex.Availability.Reader
  alias Calendex.Availability.Settings
  alias Calendex.Availability.Values.Schedule

  test "reads the zone from the settings" do
    assert Reader.time_zone() == Settings.time_zone()
  end

  test "hands out offerings only for a slug or id of the right type" do
    event_type = insert(:event_type, slug: "intro-30")
    assert Reader.event_type("intro-30").id == event_type.id
    assert Reader.event_type(:"intro-30") == nil
    assert Reader.event_type_by_id(event_type.id).slug == "intro-30"
    assert Reader.event_type_by_id(nil) == nil
    assert [_offering] = Reader.event_types()
  end

  test "builds the schedule in the owner zone" do
    offering = offering()

    assert %Schedule{time_zone: "Europe/Warsaw"} =
             Reader.rules(offering, ~U[2026-12-01 12:00:00Z])
  end
end
