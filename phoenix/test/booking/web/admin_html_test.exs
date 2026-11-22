defmodule Calendex.Booking.Web.AdminHTMLTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [rendered_to_string: 1]

  alias Calendex.Booking.Record
  alias Calendex.Booking.Web.AdminHTML

  @booking %Record{
    id: 7,
    event_type_id: 3,
    start_at: ~U[2026-12-07 08:00:00Z],
    end_at: ~U[2026-12-07 08:30:00Z],
    name: "Ada",
    email: "ada@example.com"
  }

  defp page(bookings) do
    rendered_to_string(
      AdminHTML.index(%{
        bookings: bookings,
        titles: %{3 => "Intro call"},
        time_zone: "Europe/Warsaw",
        flash: %{}
      })
    )
  end

  test "lists bookings in the owner's zone, with nav and sign-out (booking README)" do
    html = page([@booking, %{@booking | id: 8, cancelled_at: ~U[2026-12-01 00:00:00Z]}])
    assert html =~ ~s(id="admin-nav")
    assert html =~ ~s(id="logout-form")
    assert html =~ ~s(<table id="bookings">)
    assert html =~ "When (Europe/Warsaw)"
    assert html =~ ~s(id="booking-7")
    assert html =~ "Monday 7 December 2026, 09:00-09:30"
    assert html =~ "Intro call"
    assert html =~ ~s(Ada &lt;<a href="mailto:ada@example.com">ada@example.com</a>&gt;)
    assert html =~ "Booked"
    assert html =~ "Cancelled"
    refute html =~ "no-bookings"
  end

  test "says there are none" do
    html = page([])
    assert html =~ ~s(id="no-bookings")
    refute html =~ ~s(id="bookings")
  end
end
