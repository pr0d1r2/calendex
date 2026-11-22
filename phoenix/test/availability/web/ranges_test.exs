defmodule Calendex.Availability.Web.RangesTest do
  use CalendexWeb.ConnCase, async: true

  import Calendex.Availability.Factory

  alias Calendex.Availability.Web.Ranges
  alias Calendex.Availability.Web.RuleHTML

  # A conn as a range controller hands it over: session, flash and view set.
  defp handed_over(conn, view) do
    conn
    |> init_test_session(%{})
    |> fetch_flash()
    |> put_private(:phoenix_endpoint, @endpoint)
    |> Phoenix.Controller.put_view(view)
    |> Phoenix.Controller.put_format("html")
    |> Phoenix.Controller.put_root_layout(false)
  end

  @page %{
    schema: Calendex.Availability.AvailabilityRule,
    path: "/elsewhere",
    heading: "Hours"
  }

  test "renders the page the controller names, with its heading and the owner zone", %{conn: conn} do
    html =
      conn
      |> handed_over(RuleHTML)
      |> Ranges.index(@page)
      |> html_response(200)

    assert html =~ "<h1>Hours</h1>"
    assert html =~ "Europe/Warsaw"
  end

  test "goes back to the path the controller names", %{conn: conn} do
    params = %{"weekday" => "1", "start_time" => "09:00", "end_time" => "10:00"}

    answer =
      conn
      |> handed_over(RuleHTML)
      |> Ranges.create(@page, params)

    assert redirected_to(answer, 303) == "/elsewhere"
  end

  test "deletes from the schema the controller names", %{conn: conn} do
    rule = insert(:rule)

    answer =
      conn
      |> handed_over(RuleHTML)
      |> Ranges.delete(@page, to_string(rule.id))

    assert redirected_to(answer, 303) == "/elsewhere"
  end
end
