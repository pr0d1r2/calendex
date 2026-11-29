defmodule Calendex.Booking.Web.AdminControllerTest do
  use CalendexWeb.ConnCase, async: true

  import Calendex.Booking.Factory

  defp owner(conn), do: init_test_session(conn, Calendex.Auth.session())

  test "redirects to /login without the owner session (.:V11)", %{conn: conn} do
    assert redirected_to(get(conn, "/admin"), 303) == "/login"
  end

  test "lists bookings ending today or later, by start, cancelled marked (booking:T4)", %{
    conn: conn
  } do
    offering = Calendex.Availability.Factory.offering(name: "Intro call")
    later = book(offering, DateTime.add(first(), 1, :hour))
    early = book(offering, first(), cancelled_at: DateTime.utc_now())
    past = book(offering, DateTime.add(first(), -60, :day))
    gone = book(offering, DateTime.add(first(), 2, :hour), event_type_id: 0)

    html = html_response(get(owner(conn), "/admin"), 200)
    [first_row, second_row] = Enum.map([early, later], &:binary.match(html, "booking-#{&1.id}"))
    assert first_row < second_row
    refute html =~ "booking-#{past.id}\""
    assert html =~ "booking-#{gone.id}"
    assert html =~ "Meeting"
    assert html =~ "Cancelled"
    assert html =~ ~s(id="logout-form")
  end

  test "says there are no bookings", %{conn: conn} do
    assert html_response(get(owner(conn), "/admin"), 200) =~ ~s(id="no-bookings")
  end
end
