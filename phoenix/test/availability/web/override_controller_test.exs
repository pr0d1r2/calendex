defmodule Calendex.Availability.Web.OverrideControllerTest do
  use CalendexWeb.ConnCase, async: true

  import Calendex.Availability.Factory

  alias Calendex.Availability.DateOverride
  alias Calendex.Availability.Values.Override
  alias Calendex.Repo

  @christmas_eve %{
    "date" => "2026-12-24",
    "start_time" => "12:00",
    "end_time" => "17:00",
    "kind" => "remove"
  }

  defp owner(conn), do: init_test_session(conn, Calendex.Auth.session())

  defp count, do: Repo.aggregate(DateOverride, :count)

  describe "without the owner session (.:V11)" do
    test "sends GET /admin/overrides to /login with 303", %{conn: conn} do
      assert redirected_to(get(conn, "/admin/overrides"), 303) == "/login"
    end

    test "adds and deletes nothing", %{conn: conn} do
      post(conn, "/admin/overrides", %{"override" => @christmas_eve})
      override = insert(:date_override, date: ~D[2026-12-31])
      delete(conn, "/admin/overrides/#{override.id}")
      assert count() == 1
    end
  end

  describe "with the owner session" do
    setup %{conn: conn}, do: %{conn: owner(conn)}

    test "shows the overrides, the zone and the form", %{conn: conn} do
      override = insert(:date_override)
      html = html_response(get(conn, "/admin/overrides"), 200)

      assert html =~
               ~r{<tr id="override-#{override.id}">\s*<td>December 24, 2026</td>\s*<td>09:00-17:00</td>\s*<td>Remove hours</td>}

      assert html =~ ~s(id="time-zone")
      assert html =~ ~s(id="override-form")
      assert html =~ ~s(id="delete-override-#{override.id}")
    end

    test "adds an override and goes back to the page with 303", %{conn: conn} do
      answer = post(conn, "/admin/overrides", %{"override" => @christmas_eve})
      assert redirected_to(answer, 303) == "/admin/overrides"
    end

    test "stores the override as typed, wall-clock (availability:V2)", %{conn: conn} do
      post(conn, "/admin/overrides", %{"override" => @christmas_eve})

      stored = Repo.one!(DateOverride)

      assert DateOverride.to_override(stored) ==
               %Override{
                 date: ~D[2026-12-24],
                 start_time: "12:00",
                 end_time: "17:00",
                 kind: :remove
               }
    end

    test "refuses another kind with 422 and the page again", %{conn: conn} do
      params = %{"override" => %{@christmas_eve | "kind" => "block"}}
      html = html_response(post(conn, "/admin/overrides", params), 422)
      assert html =~ ~s(id="errors")
      assert html =~ "Kind is not included in the list"
      assert html =~ ~s(id="overrides")
      assert html =~ ~s(value="2026-12-24")
    end

    test "deletes an override and goes back to the page with 303", %{conn: conn} do
      answer = delete(conn, "/admin/overrides/#{insert(:date_override).id}")
      assert {redirected_to(answer, 303), count()} == {"/admin/overrides", 0}
    end

    test "answers 400 without the override fields", %{conn: conn} do
      assert_error_sent 400, fn -> post(conn, "/admin/overrides", @christmas_eve) end
    end
  end
end
