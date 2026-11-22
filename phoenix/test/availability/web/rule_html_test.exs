defmodule Calendex.Availability.Web.RuleHTMLTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [rendered_to_string: 1]

  alias Calendex.Availability.AvailabilityRule
  alias Calendex.Availability.Web.RuleHTML

  defp page(ranges, changeset) do
    %{
      flash: %{},
      heading: "Weekly availability",
      time_zone: "Europe/Warsaw",
      ranges: ranges,
      changeset: changeset
    }
    |> RuleHTML.index()
    |> rendered_to_string()
  end

  defp empty, do: Ecto.Changeset.change(%AvailabilityRule{})

  test "lists the ranges as #rules, rows #rule-<id> with the day name and HH:MM-HH:MM" do
    rule = %AvailabilityRule{id: 3, weekday: 0, start_time: ~T[09:00:00], end_time: ~T[12:30:00]}
    html = page([rule], empty())
    assert html =~ ~s(<table id="rules">)
    assert html =~ ~r{<tr id="rule-3">\s*<td>Sunday</td>\s*<td>09:00-12:30</td>}
    assert html =~ ~s(id="delete-rule-3")
    assert html =~ ~s(action="/admin/availability/3")
  end

  test "offers the weekdays Monday first, values 0 Sunday .. 6 Saturday" do
    html = page([], empty())
    [select] = Regex.run(~r{<select name="rule\[weekday\]".*?</select>}s, html)
    values = Regex.scan(~r/value="(\d)"/, select, capture: :all_but_first)
    assert List.flatten(values) == ~w(1 2 3 4 5 6 0)
    assert select =~ ~s(<option value="1">Monday</option>)
  end

  test "posts rule[...] to /admin/availability as #rule-form" do
    html = page([], empty())

    assert html =~
             ~r/<form[^>]*action="\/admin\/availability"[^>]*method="post"[^>]*id="rule-form"/

    assert html =~ ~s(name="rule[start_time]")
    assert html =~ ~s(name="rule[end_time]")
    assert html =~ ~s(type="time")
  end

  test "keeps what a refused form sent" do
    changeset =
      %{"weekday" => "3", "start_time" => "10:00", "end_time" => "09:00"}
      |> AvailabilityRule.changeset()
      |> Map.put(:action, :insert)

    html = page([], changeset)
    assert html =~ ~s(<option selected value="3">Wednesday</option>)
    assert html =~ ~s(value="09:00")
    assert html =~ "To must be after the start time"
  end

  test "names the days 0 Sunday .. 6 Saturday" do
    assert Enum.map(0..6, &RuleHTML.day_name/1) ==
             ~w(Sunday Monday Tuesday Wednesday Thursday Friday Saturday)
  end

  test "labels the fields as Rails does" do
    assert RuleHTML.labels() == %{weekday: "Weekday", start_time: "From", end_time: "To"}
  end
end
