defmodule Calendex.Booking.Web.PagesTest do
  use CalendexWeb.ConnCase, async: true

  alias Calendex.Booking.Web.Pages

  setup %{conn: conn} do
    conn =
      conn
      |> bypass_through(CalendexWeb.Router, [:browser])
      |> get("/")

    %{conn: conn}
  end

  test "problem/2 renders each refusal with its status (booking README)", %{conn: conn} do
    statuses = [not_found: 404, gone: 410, taken: 409, google: 503, start_at: 422]

    for {key, status} <- statuses do
      answer = Pages.problem(conn, key)
      assert answer.status == status
      assert answer.resp_body =~ ~s(id="problem")
    end
  end

  test "see_other/2 is 303 to the path", %{conn: conn} do
    assert redirected_to(Pages.see_other(conn, "/b/x"), 303) == "/b/x"
  end

  test "zone/1 is the tz when known, else the owner's" do
    assert Pages.zone("UTC") == "UTC"
    assert Pages.zone("Mars/Olympus") == "Europe/Warsaw"
  end
end
