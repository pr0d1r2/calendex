defmodule Calendex.Booking.Web.ConfirmationControllerTest do
  use CalendexWeb.ConnCase, async: true

  import Calendex.Booking.Factory

  setup do
    %{offering: seed()}
  end

  test "GET /b/:token shows the active booking", %{conn: conn, offering: offering} do
    book(offering, first(), token: "t0k")
    html = html_response(get(conn, "/b/t0k"), 200)
    assert html =~ ~s(data-status="active">Booked: Intro call)
    assert html =~ ~s(id="cancel-form")
    assert html =~ ">Your booking - Calendex</title>"
  end

  test "shows a cancelled booking as such", %{conn: conn, offering: offering} do
    book(offering, first(), token: "t0k", cancelled_at: DateTime.utc_now())
    assert html_response(get(conn, "/b/t0k"), 200) =~ ~s(data-status="cancelled")
  end

  test "is 404 for an unknown token", %{conn: conn} do
    assert html_response(get(conn, "/b/not-a-real-token"), 404) =~ ~s(id="problem")
  end
end
