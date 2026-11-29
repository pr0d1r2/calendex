defmodule Calendex.Booking.WeekTest do
  use Calendex.DataCase, async: true

  import Calendex.Booking.Factory

  alias Calendex.Booking.Openings
  alias Calendex.Booking.Week
  alias Calendex.Calendar.Google

  @now ~U[2026-12-06 23:30:00Z]

  setup do
    offering = seed()
    %{openings: %Openings{offering: offering, zone: "Europe/Warsaw", now: DateTime.utc_now()}}
  end

  describe "pack/2 and unpack/4" do
    test "carry a page view's week to its socket mount, Google not asked again", %{
      openings: openings
    } do
      week = Week.build(openings, week())
      packed = Week.pack(week, @now)
      assert Week.unpack(packed, openings.offering, "Europe/Warsaw", @now) == {:ok, week}
      later = DateTime.add(@now, 10, :second)
      assert Week.unpack(packed, openings.offering, "Europe/Warsaw", later) == {:ok, week}
    end

    test "packed/3 and reused/4: a page view's week, then its socket mount's", %{
      openings: openings
    } do
      param = Date.to_iso8601(week())
      packed = Week.packed(openings.offering, "Europe/Warsaw", param)
      week = Week.reused(packed, openings.offering, "Europe/Warsaw", nil)
      assert {week.first, length(week.starts)} == {week(), 5 * 16}
      assert Week.reused(nil, openings.offering, "Europe/Warsaw", param) == week
    end

    # root C4: free/busy is never cached; a reconnect later, or another
    # zone, computes the week anew.
    test "are stale after 10 s, in another zone, or without a packed week", %{
      openings: openings
    } do
      packed =
        openings
        |> Week.build(week())
        |> Week.pack(@now)

      later = DateTime.add(@now, 11, :second)
      assert Week.unpack(packed, openings.offering, "Europe/Warsaw", later) == :stale
      assert Week.unpack(packed, openings.offering, "UTC", @now) == :stale
      assert Week.unpack(nil, openings.offering, "Europe/Warsaw", @now) == :stale
    end
  end

  test "builds 7 days of starts, Google asked", %{openings: openings} do
    week = Week.build(openings, week())
    assert {week.tz, week.first, week.google_down} == {"Europe/Warsaw", week(), false}
    assert length(week.starts) == 5 * 16
  end

  test "leaves Google's busy out when it fails, and says so (.:V5)", %{openings: openings} do
    Calendex.Calendar.Factory.insert(:calendar_credential)
    bypass = Google.open()
    Bypass.stub(bypass, "POST", "/calendar/v3/freeBusy", &Google.reply(&1, "error-500", 500))

    week = Week.build(openings, week())
    assert week.google_down
    assert length(week.starts) == 5 * 16
  end

  test "of/4 builds the week of an offering from the param, now given or not", %{
    openings: openings
  } do
    param = Date.to_iso8601(week())
    assert Week.of(openings.offering, "UTC", param).first == week()
    assert Week.of(openings.offering, "UTC", "x", now: @now).first == ~D[2026-12-06]
  end

  test "first/3 reads YYYY-MM-DD, else today in the zone" do
    assert Week.first("2026-12-14", "UTC", @now) == ~D[2026-12-14]
    assert Week.first("2026-13-01", "Europe/Warsaw", @now) == ~D[2026-12-07]
    assert Week.first("20261214", "UTC", @now) == ~D[2026-12-06]
    assert Week.first(nil, "UTC", @now) == ~D[2026-12-06]
  end

  test "days/1 groups the starts by local date, 7 dates in order", %{openings: openings} do
    week = %Week{
      offering: openings.offering,
      tz: "Europe/Warsaw",
      first: ~D[2026-12-07],
      starts: [~U[2026-12-07 23:30:00Z], ~U[2026-12-07 08:00:00Z]],
      google_down: false
    }

    [{monday, [nine]}, {tuesday, [past_midnight]} | rest] = Week.days(week)
    assert {monday, tuesday, length(rest)} == {~D[2026-12-07], ~D[2026-12-08], 5}
    assert {nine.hour, past_midnight.hour} == {9, 0}
    assert Week.previous(week) == ~D[2026-11-30]
    assert Week.following(week) == ~D[2026-12-14]
  end
end
