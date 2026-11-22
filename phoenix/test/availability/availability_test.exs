defmodule Calendex.AvailabilityTest do
  use Calendex.DataCase, async: true

  import Calendex.Availability.Factory

  alias Calendex.Availability
  alias Calendex.Availability.Values.Offering
  alias Calendex.Availability.Values.Override
  alias Calendex.Availability.Values.Schedule
  alias Calendex.HubGraph

  test "boundary deps are the hub graph's (phoenix/lib V1)" do
    assert HubGraph.boundary_deps(Calendex.Availability) == HubGraph.hub_deps("availability")
  end

  test "exports the values and the web modules, not the records" do
    opts = HubGraph.boundary_opts(Calendex.Availability)
    assert Keyword.fetch!(opts, :exports) == [{Values, :all}, {Web, :all}]
  end

  describe "time_zone/0 (.:V4)" do
    test "is CALENDEX_TIME_ZONE, Europe/Warsaw by default" do
      assert Availability.time_zone() == "Europe/Warsaw"
    end
  end

  describe "event_types/0" do
    test "lists the active ones as offerings, by name" do
      insert(:event_type, name: "Zoom chat", slug: "zoom")
      insert(:event_type, name: "Intro", slug: "intro-30")
      insert(:event_type, active: false)
      assert Enum.map(Availability.event_types(), & &1.slug) == ["intro-30", "zoom"]
    end

    test "hands out values, not records" do
      insert(:event_type)
      assert [%Offering{}] = Availability.event_types()
    end
  end

  describe "event_type/1" do
    test "finds an active one by slug" do
      insert(:event_type, slug: "intro-30")
      assert %Offering{slug: "intro-30"} = Availability.event_type("intro-30")
    end

    test "is nil for an inactive one" do
      insert(:event_type, slug: "intro-30", active: false)
      assert Availability.event_type("intro-30") == nil
    end

    test "is nil for an unknown or missing slug" do
      assert Availability.event_type("nope") == nil
      assert Availability.event_type(nil) == nil
    end
  end

  describe "event_type_by_id/1" do
    test "finds one by id, inactive too" do
      event_type = insert(:event_type, active: false)
      assert Availability.event_type_by_id(event_type.id).id == event_type.id
    end

    test "is nil for an unknown id or one that is not an integer" do
      assert Availability.event_type_by_id(0) == nil
      assert Availability.event_type_by_id("1") == nil
    end
  end

  describe "rules/2 (availability §I, .:V3, .:V4)" do
    # 23:30 UTC on 30 Nov 2026 is already 1 Dec in Warsaw.
    @now ~U[2026-11-30 23:30:00Z]

    setup do
      %{offering: offering(horizon_days: 7)}
    end

    defp override_on(date, kind \\ "remove") do
      insert(:date_override,
        date: date,
        kind: kind,
        start_time: ~T[10:00:00],
        end_time: ~T[11:00:00]
      )
    end

    test "names the owner zone", %{offering: offering} do
      assert %Schedule{time_zone: "Europe/Warsaw"} = Availability.rules(offering, @now)
    end

    test "hands out every weekly range, by weekday then start", %{offering: offering} do
      insert(:rule, weekday: 2, start_time: ~T[09:00:00], end_time: ~T[12:00:00])
      insert(:rule, weekday: 1, start_time: ~T[13:00:00], end_time: ~T[17:00:00])
      assert Enum.map(Availability.rules(offering, @now).weekly, & &1.weekday) == [1, 2]
    end

    test "hands out the overrides from today to today + horizon, in the owner zone",
         %{offering: offering} do
      for date <- [~D[2026-11-30], ~D[2026-12-01], ~D[2026-12-08], ~D[2026-12-09]],
          do: override_on(date)

      assert Enum.map(Availability.rules(offering, @now).overrides, & &1.date) ==
               [~D[2026-12-01], ~D[2026-12-08]]
    end

    test "hands out both kinds as values", %{offering: offering} do
      override_on(~D[2026-12-02], "add")

      assert Availability.rules(offering, @now).overrides == [
               %Override{date: ~D[2026-12-02], start_time: "10:00", end_time: "11:00", kind: :add}
             ]
    end

    test "takes now from the clock unless given", %{offering: offering} do
      assert %Schedule{weekly: [], overrides: []} = Availability.rules(offering)
    end
  end
end
