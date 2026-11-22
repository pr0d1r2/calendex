defmodule Calendex.Availability.DateOverrideTest do
  use Calendex.DataCase, async: true

  import Calendex.Availability.Factory

  alias Calendex.Availability.DateOverride
  alias Calendex.Availability.Values.Override

  @eve %{"date" => "2026-12-24", "start_time" => "09:00", "end_time" => "12:00", "kind" => "add"}

  defp changeset(params) do
    @eve
    |> Map.merge(params)
    |> DateOverride.changeset()
  end

  defp errors(params) do
    params
    |> changeset()
    |> errors_on()
  end

  test "requires a date and a kind" do
    assert %{date: ["can't be blank"], kind: ["can't be blank"]} =
             errors(%{"date" => "", "kind" => ""})
  end

  test "takes add or remove only" do
    assert errors(%{"kind" => "remove"}) == %{}
    assert errors(%{"kind" => "block"}).kind == ["is not included in the list"]
  end

  test "names its kinds" do
    assert DateOverride.kinds() == ["add", "remove"]
  end

  test "is refused by the database for another kind" do
    assert_raise Ecto.ConstraintError, ~r/date_overrides_kind/, fn ->
      Repo.insert!(%DateOverride{
        date: ~D[2026-12-24],
        start_time: ~T[09:00:00],
        end_time: ~T[12:00:00],
        kind: "block"
      })
    end
  end

  describe "overlap" do
    setup do
      insert(:date_override, kind: "add", start_time: ~T[09:00:00], end_time: ~T[12:00:00])
      :ok
    end

    test "refuses overlapping hours of the same kind on the same date" do
      assert errors(%{"start_time" => "11:00", "end_time" => "13:00"}).base ==
               ["overlaps another range"]
    end

    test "accepts hours removed over hours added (remove wins, .:V3)" do
      assert changeset(%{"kind" => "remove", "start_time" => "11:00", "end_time" => "13:00"}).valid?
    end

    test "accepts the same hours on another date" do
      assert changeset(%{"date" => "2026-12-25"}).valid?
    end
  end

  test "lists by date, then start" do
    later = insert(:date_override, date: ~D[2026-12-31])

    afternoon =
      insert(:date_override,
        date: ~D[2026-12-24],
        start_time: ~T[13:00:00],
        end_time: ~T[14:00:00]
      )

    morning =
      insert(:date_override,
        date: ~D[2026-12-24],
        start_time: ~T[08:00:00],
        end_time: ~T[09:00:00]
      )

    assert Enum.map(DateOverride.listed(), & &1.id) == [morning.id, afternoon.id, later.id]
  end

  test "hands out the overrides between two dates, both included, as values" do
    for day <- [23, 24, 26, 27], do: insert(:date_override, date: Date.new!(2026, 12, day))

    between = DateOverride.between(~D[2026-12-24], ~D[2026-12-26])

    assert Enum.map(between, & &1.date) ==
             [~D[2026-12-24], ~D[2026-12-26]]
  end

  test "hands out the date, HH:MM wall-clock times and the kind" do
    add = insert(:date_override, kind: "add", start_time: ~T[18:00:00], end_time: ~T[20:00:00])
    remove = insert(:date_override, date: ~D[2026-12-25])

    assert DateOverride.to_override(add) ==
             %Override{date: ~D[2026-12-24], start_time: "18:00", end_time: "20:00", kind: :add}

    assert DateOverride.to_override(remove).kind == :remove
  end
end
