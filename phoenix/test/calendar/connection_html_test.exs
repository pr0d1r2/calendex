defmodule Calendex.Calendar.ConnectionHTMLTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [rendered_to_string: 1]

  alias Calendex.Calendar.ConnectionHTML

  defp page(assigns) do
    %{notice: nil, alert: nil}
    |> Map.merge(assigns)
    |> ConnectionHTML.show()
    |> rendered_to_string()
    |> LazyHTML.from_fragment()
  end

  defp ids(html, selector), do: attr(html, selector, "id")

  defp attr(html, selector, name) do
    html
    |> LazyHTML.query(selector)
    |> LazyHTML.attribute(name)
  end

  test "disconnected: status, then the connect link, then the logout form (.:V1)" do
    html = page(%{connected: false})
    assert ids(html, "main > [id]") == ["calendar-status", "calendar-connect", "logout-form"]

    assert attr(html, "#calendar-connect", "href") == ["/admin/calendar/connect"]
  end

  test "connected: status, then the disconnect form, then the logout form" do
    html = page(%{connected: true})

    assert ids(html, "main > [id]") == [
             "calendar-status",
             "calendar-disconnect-form",
             "logout-form"
           ]

    assert attr(html, "#calendar-disconnect-form", "action") == ["/admin/calendar/disconnect"]
    assert attr(html, "#calendar-disconnect-form", "method") == ["post"]
  end

  test "says whether the calendar is connected in data-connected" do
    html = page(%{connected: true})
    assert attr(html, "#calendar-status", "data-connected") == ["true"]
  end

  test "shows the notice and the alert" do
    html = page(%{connected: false, notice: "done", alert: "careful"})

    assert ids(html, "main > p[id^=calendar-]") == [
             "calendar-notice",
             "calendar-alert",
             "calendar-status"
           ]
  end
end
