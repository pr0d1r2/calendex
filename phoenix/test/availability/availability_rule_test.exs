defmodule Calendex.Availability.AvailabilityRuleTest do
  use Calendex.DataCase, async: true

  import Calendex.Availability.Factory

  alias Calendex.Availability.AvailabilityRule
  alias Calendex.Availability.Values.Weekly

  @monday %{"weekday" => "1", "start_time" => "09:00", "end_time" => "17:00"}

  defp errors(params) do
    @monday
    |> Map.merge(params)
    |> AvailabilityRule.changeset()
    |> errors_on()
  end

  test "requires a weekday" do
    assert errors(%{"weekday" => ""}).weekday == ["can't be blank"]
  end

  test "takes weekdays 0 Sunday .. 6 Saturday only" do
    assert errors(%{"weekday" => "0"}) == %{}
    assert errors(%{"weekday" => "6"}) == %{}
    assert errors(%{"weekday" => "7"}).weekday == ["must be less than or equal to 6"]
    assert errors(%{"weekday" => "-1"}).weekday == ["must be greater than or equal to 0"]
    assert errors(%{"weekday" => "1.5"}).weekday == ["is invalid"]
  end

  test "is refused by the database outside 0..6" do
    assert_raise Ecto.ConstraintError, ~r/availability_rules_weekday_range/, fn ->
      Repo.insert!(%AvailabilityRule{
        weekday: 7,
        start_time: ~T[09:00:00],
        end_time: ~T[17:00:00]
      })
    end
  end

  test "lists by weekday, then start" do
    late = insert(:rule, weekday: 1, start_time: ~T[13:00:00], end_time: ~T[17:00:00])
    early = insert(:rule, weekday: 1, start_time: ~T[09:00:00], end_time: ~T[12:00:00])
    sunday = insert(:rule, weekday: 0)
    assert Enum.map(AvailabilityRule.listed(), & &1.id) == [sunday.id, early.id, late.id]
  end

  test "hands out the weekday and HH:MM wall-clock times" do
    rule = insert(:rule, weekday: 5, start_time: ~T[08:30:00], end_time: ~T[12:15:00])

    assert AvailabilityRule.to_weekly(rule) ==
             %Weekly{weekday: 5, start_time: "08:30", end_time: "12:15"}
  end
end
