defmodule Calendex.Booking.Web.EventTypeControllerTest do
  use CalendexWeb.ConnCase, async: true

  import Calendex.Booking.Factory

  alias Calendex.Booking.Web.EventTypeController

  test "routes / and /:slug here (root §I)" do
    assert %{plug: EventTypeController, plug_opts: :index} =
             Phoenix.Router.route_info(CalendexWeb.Router, "GET", "/", "localhost")

    assert %{plug: EventTypeController, plug_opts: :show} =
             Phoenix.Router.route_info(CalendexWeb.Router, "GET", "/intro-30", "localhost")
  end

  describe "GET /" do
    test "lists the active event types", %{conn: conn} do
      seed()
      Calendex.Availability.Factory.insert(:event_type, slug: "hidden", active: false)
      html = html_response(get(conn, "/"), 200)
      assert html =~ ~s(<a href="/intro-30">)
      refute html =~ "hidden"
      assert html =~ ">Book a meeting - Calendex</title>"
    end

    test "says when there is nothing", %{conn: conn} do
      assert html_response(get(conn, "/"), 200) =~ ~s(id="no-event-types")
    end
  end

  describe "GET /:slug" do
    setup do
      %{offering: seed()}
    end

    test "renders the slot page LiveView, week and tz as asked (root §I)", %{conn: conn} do
      week = Date.to_iso8601(week())
      html = html_response(get(conn, "/intro-30?week=#{week}&tz=UTC"), 200)
      assert html =~ "data-phx-session"
      assert html =~ ~s(id="booking-form")
      assert html =~ ~s(id="slot-#{DateTime.to_unix(first())}")
      assert html =~ "Times in UTC"
    end

    test "an unknown tz is the owner's zone", %{conn: conn} do
      assert html_response(get(conn, "/intro-30?tz=Mars/Olympus"), 200) =~
               "Times in Europe/Warsaw"
    end

    test "an unknown slug is the 404 problem page", %{conn: conn} do
      assert html_response(get(conn, "/nothing-here"), 404) =~ ~s(id="problem")
    end
  end
end
