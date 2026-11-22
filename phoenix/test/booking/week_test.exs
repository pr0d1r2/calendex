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
