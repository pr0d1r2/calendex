defmodule Calendex.Availability.Values.OfferingTest do
  use ExUnit.Case, async: true

  alias Calendex.Availability.Values.Offering

  test "holds the booker-side fields of the reading, nothing else" do
    keys =
      Offering
      |> struct!(fields())
      |> Map.from_struct()
      |> Map.keys()

    given = Keyword.keys(fields())
    assert Enum.sort(keys) == Enum.sort(given)
  end

  test "needs every field" do
    assert_raise ArgumentError, fn -> struct!(Offering, slug: "intro-30") end
  end

  defp fields do
    [
      id: 1,
      slug: "intro-30",
      name: "Intro call",
      duration_min: 30,
      buffer_before_min: 0,
      buffer_after_min: 0,
      min_notice_min: 0,
      horizon_days: 60,
      questions: []
    ]
  end
end
