defmodule Calendex.Booking.Web.FindBookingTest do
  use CalendexWeb.ConnCase, async: true

  import Calendex.Booking.Factory

  alias Calendex.Booking.Web.FindBooking

  setup %{conn: conn} do
    conn =
      conn
      |> bypass_through(CalendexWeb.Router, [:browser])
      |> get("/")

    %{conn: conn, offering: Calendex.Availability.Factory.offering()}
  end

  defp call(conn, token), do: FindBooking.call(%{conn | path_params: %{"token" => token}}, [])

  test "assigns the token's booking", %{conn: conn, offering: offering} do
    booking = book(offering, first(), token: "t0k")
    conn = call(conn, "t0k")
    refute conn.halted
    assert {conn.assigns.booking.id, conn.assigns.token} == {booking.id, "t0k"}
  end

  test "is 404 for an unknown token", %{conn: conn} do
    conn = call(conn, "nope")
    assert conn.halted
    assert conn.status == 404
  end

  test "is 410 once the booking started (booking:V4, .:V9)", %{conn: conn, offering: offering} do
    book(offering, DateTime.add(first(), -60, :day), token: "old")
    conn = call(conn, "old")
    assert {conn.halted, conn.status} == {true, 410}
    assert conn.resp_body =~ "has started"
  end

  test "init/1 passes its options on" do
    assert FindBooking.init(:x) == :x
  end
end
