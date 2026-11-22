defmodule Calendex.Availability.Web.OverrideHTMLTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [rendered_to_string: 1]

  alias Calendex.Availability.DateOverride
  alias Calendex.Availability.Web.OverrideHTML

  defp page(ranges) do
    %{
      flash: %{},
      heading: "Date overrides",
      time_zone: "Europe/Warsaw",
      ranges: ranges,
      changeset: Ecto.Changeset.change(%DateOverride{})
    }
    |> OverrideHTML.index()
    |> rendered_to_string()
  end

  test "lists the overrides as #overrides, rows #override-<id>: long date, hours, kind" do
    override = %DateOverride{
      id: 4,
      date: ~D[2026-12-07],
      start_time: ~T[18:00:00],
      end_time: ~T[20:00:00],
      kind: "add"
    }

    html = page([override])
    assert html =~ ~s(<table id="overrides">)

    assert html =~
             ~r{<tr id="override-4">\s*<td>December 07, 2026</td>\s*<td>18:00-20:00</td>\s*<td>Add hours</td>}

    assert html =~ ~s(id="delete-override-4")
  end

  test "posts override[...] to /admin/overrides as #override-form" do
    html = page([])

    assert html =~
             ~r/<form[^>]*action="\/admin\/overrides"[^>]*method="post"[^>]*id="override-form"/

    for field <- ~w(date start_time end_time kind),
        do: assert(html =~ ~s(name="override[#{field}]"))

    assert html =~ ~s(type="date")
  end

  test "offers the kinds add and remove" do
    html = page([])
    assert html =~ ~s(<option value="add">Add hours</option>)
    assert html =~ ~s(<option value="remove">Remove hours</option>)
  end

  test "says which zone the hours are in" do
    assert page([]) =~ ~s(id="time-zone")
  end

  test "names the kinds" do
    assert {OverrideHTML.kind_name("add"), OverrideHTML.kind_name("remove")} ==
             {"Add hours", "Remove hours"}
  end

  test "labels the fields as Rails does" do
    assert OverrideHTML.labels() == %{
             date: "Date",
             start_time: "From",
             end_time: "To",
             kind: "Kind"
           }
  end
end
