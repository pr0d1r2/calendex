defmodule Calendex.Availability.TimeRangeTest do
  use Calendex.DataCase, async: true

  import Calendex.Availability.Factory

  alias Calendex.Availability.AvailabilityRule
  alias Calendex.Availability.DateOverride
  alias Calendex.Availability.TimeRange

  @monday %{"weekday" => "1", "start_time" => "09:00", "end_time" => "17:00"}

  defp rule(params) do
    @monday
    |> Map.merge(params)
    |> AvailabilityRule.changeset()
  end

  defp insert_rule(params) do
    params
    |> rule()
    |> Repo.insert!()
  end

  defp errors(changeset), do: errors_on(changeset)

  defp refused_fields(changeset) do
    changeset
    |> errors()
    |> Map.keys()
  end

  # The column as PostgreSQL holds it, as text: no Elixir type in between.
  defp stored(table, id, column) do
    %{rows: [[text]]} =
      Repo.query!("SELECT #{column}::text FROM #{table} WHERE id = $1", [id])

    text
  end

  test "requires both ends" do
    assert %{start_time: ["can't be blank"], end_time: ["can't be blank"]} =
             errors(rule(%{"start_time" => "", "end_time" => ""}))
  end

  describe "start before end (availability:V1)" do
    test "refuses an end before the start" do
      refute rule(%{"start_time" => "17:00", "end_time" => "09:00"}).valid?
    end

    test "refuses an empty range" do
      assert errors(rule(%{"end_time" => "09:00"})).end_time == ["must be after the start time"]
    end

    test "is refused by the database too" do
      assert_raise Ecto.ConstraintError, ~r/availability_rules_start_before_end/, fn ->
        Repo.insert!(%AvailabilityRule{
          weekday: 1,
          start_time: ~T[09:00:00],
          end_time: ~T[08:00:00]
        })
      end
    end

    test "refuses a time that is not one" do
      assert errors(rule(%{"start_time" => "25:00"})).start_time == ["is invalid"]
    end

    test "takes the latest end, 23:59" do
      assert rule(%{"end_time" => "23:59"}).valid?
    end
  end

  describe "overlap" do
    setup do
      %{stored: insert(:rule, start_time: ~T[09:00:00], end_time: ~T[12:00:00])}
    end

    test "refuses a range overlapping a sibling" do
      assert errors(rule(%{"start_time" => "11:00", "end_time" => "13:00"})).base ==
               ["overlaps another range"]
    end

    test "refuses a range inside a sibling" do
      refute rule(%{"start_time" => "10:00", "end_time" => "11:00"}).valid?
    end

    test "refuses a range around a sibling" do
      refute rule(%{"start_time" => "08:00", "end_time" => "13:00"}).valid?
    end

    test "accepts a range that touches a sibling" do
      assert rule(%{"start_time" => "12:00", "end_time" => "13:00"}).valid?
      assert rule(%{"start_time" => "08:00", "end_time" => "09:00"}).valid?
    end

    test "accepts the same hours on another weekday" do
      assert rule(%{"weekday" => "2", "start_time" => "09:00", "end_time" => "12:00"}).valid?
    end

    test "lets a stored range be checked again, not against itself", %{stored: stored} do
      changeset =
        stored
        |> change()
        |> TimeRange.validate(fn _changeset -> AvailabilityRule end)

      assert changeset.valid?
    end

    test "is not looked for while the range is already refused" do
      changeset = rule(%{"start_time" => "11:00", "end_time" => "10:00"})
      assert refused_fields(changeset) == [:end_time]
    end
  end

  describe "wall-clock storage (availability:V2, .:V4)" do
    test "stores the time as typed, never shifted to UTC" do
      rule = insert_rule(%{})
      assert stored("availability_rules", rule.id, "start_time") == "09:00:00"
    end

    test "stores a time of the spring-forward night as typed (Europe/Warsaw, 2026-03-29)" do
      rule = insert_rule(%{"weekday" => "0", "start_time" => "02:00", "end_time" => "03:00"})

      assert stored("availability_rules", rule.id, "start_time") == "02:00:00"
      assert TimeRange.clock(Repo.reload!(rule).start_time) == "02:00"
    end

    test "stores a time of the fall-back night as typed (Europe/Warsaw, 2026-10-25)" do
      params = %{
        "date" => "2026-10-25",
        "start_time" => "02:30",
        "end_time" => "03:30",
        "kind" => "add"
      }

      override =
        params
        |> DateOverride.changeset()
        |> Repo.insert!()

      assert stored("date_overrides", override.id, "start_time") == "02:30:00"
      assert TimeRange.clock(Repo.reload!(override).end_time) == "03:30"
    end
  end

  test "writes a wall-clock time as HH:MM" do
    assert TimeRange.clock(~T[08:05:59]) == "08:05"
  end
end
