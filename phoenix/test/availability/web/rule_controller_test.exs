defmodule Calendex.Availability.Web.RuleControllerTest do
  use CalendexWeb.ConnCase, async: true

  import Calendex.Availability.Factory

  alias Calendex.Availability.AvailabilityRule
  alias Calendex.Availability.Values.Weekly
  alias Calendex.Repo

  @monday %{"weekday" => "1", "start_time" => "09:00", "end_time" => "17:00"}

  defp owner(conn), do: init_test_session(conn, Calendex.Auth.session())

  defp count, do: Repo.aggregate(AvailabilityRule, :count)

  describe "without the owner session (.:V11)" do
    test "sends GET /admin/availability to /login with 303", %{conn: conn} do
      assert redirected_to(get(conn, "/admin/availability"), 303) == "/login"
    end

    test "adds and deletes nothing", %{conn: conn} do
      post(conn, "/admin/availability", %{"rule" => @monday})
      rule = insert(:rule, weekday: 2)
      delete(conn, "/admin/availability/#{rule.id}")
      assert count() == 1
    end
  end

  describe "with the owner session" do
    setup %{conn: conn}, do: %{conn: owner(conn)}

    test "shows the weekly ranges, the zone and the form", %{conn: conn} do
      rule = insert(:rule)
      html = html_response(get(conn, "/admin/availability"), 200)
      assert html =~ ~r{<tr id="rule-#{rule.id}">\s*<td>Monday</td>\s*<td>09:00-17:00</td>}
      assert html =~ ~s(<p id="time-zone">Times are wall-clock in Europe/Warsaw.</p>)
      assert html =~ ~s(id="rule-form")
      assert html =~ ~s(id="delete-rule-#{rule.id}")
    end

    test "adds a range and goes back to the page with 303", %{conn: conn} do
      answer = post(conn, "/admin/availability", %{"rule" => @monday})
      assert redirected_to(answer, 303) == "/admin/availability"
    end

    test "stores the range as typed, wall-clock (availability:V2)", %{conn: conn} do
      post(conn, "/admin/availability", %{"rule" => @monday})
      rule = Repo.one!(AvailabilityRule)

      assert AvailabilityRule.to_weekly(rule) ==
               %Weekly{weekday: 1, start_time: "09:00", end_time: "17:00"}
    end

    test "says it saved", %{conn: conn} do
      answer = post(conn, "/admin/availability", %{"rule" => @monday})
      html = html_response(get(recycle(answer), "/admin/availability"), 200)
      assert html =~ ~s(<p id="notice">Saved.</p>)
    end

    test "refuses an end before the start with 422 and the page again (availability:V1)",
         %{conn: conn} do
      params = %{"rule" => Map.put(@monday, "end_time", "08:00")}
      html = html_response(post(conn, "/admin/availability", params), 422)
      assert html =~ ~s(id="errors")
      assert html =~ "To must be after the start time"
      assert html =~ ~s(id="rules")
      assert html =~ ~s(value="08:00")
    end

    test "refuses an overlapping range", %{conn: conn} do
      insert(:rule)
      params = %{"rule" => %{@monday | "start_time" => "16:00", "end_time" => "18:00"}}
      html = html_response(post(conn, "/admin/availability", params), 422)
      assert {html =~ "<li>overlaps another range</li>", count()} == {true, 1}
    end

    test "deletes a range and goes back to the page with 303", %{conn: conn} do
      answer = delete(conn, "/admin/availability/#{insert(:rule).id}")
      assert {redirected_to(answer, 303), count()} == {"/admin/availability", 0}
      assert html_response(get(recycle(answer), "/admin/availability"), 200) =~ "Deleted."
    end

    test "answers 404 for an unknown range", %{conn: conn} do
      assert_error_sent 404, fn -> delete(conn, "/admin/availability/0") end
    end

    test "answers 400 without the rule fields", %{conn: conn} do
      assert_error_sent 400, fn -> post(conn, "/admin/availability", %{"weekday" => "1"}) end
    end
  end
end
