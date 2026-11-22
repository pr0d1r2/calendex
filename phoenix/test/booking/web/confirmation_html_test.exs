defmodule Calendex.Booking.Web.ConfirmationHTMLTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [rendered_to_string: 1]

  alias Calendex.Booking.Record
  alias Calendex.Booking.Web.ConfirmationHTML

  @booking %Record{
    start_at: ~U[2026-12-07 08:00:00Z],
    end_at: ~U[2026-12-07 08:30:00Z],
    tz: "Europe/Warsaw",
    meet_url: "https://meet.google.com/abc"
  }

  defp page(cancelled) do
    rendered_to_string(
      ConfirmationHTML.show(%{
        booking: @booking,
        title: "Intro call",
        token: "t0k",
        cancelled: cancelled
      })
    )
  end

  test "an active booking: status, time in the booker's zone, Meet, reschedule and cancel" do
    html = page(false)
    assert html =~ ~s(id="booking-status" data-status="active">Booked: Intro call)
    assert html =~ "Monday 7 December 2026, 09:00-09:30 (Europe/Warsaw)"
    assert html =~ ~s(href="https://meet.google.com/abc" id="meet-link")
    assert html =~ ~s(href="/b/t0k/reschedule" id="reschedule-link")
    assert html =~ ~s(action="/b/t0k/cancel")
    assert html =~ ~s(id="cancel-form")
  end

  test "a cancelled booking: status only, no Meet, no forms" do
    html = page(true)
    assert html =~ ~s(data-status="cancelled">Cancelled: Intro call)
    refute html =~ "meet-link"
    refute html =~ "reschedule-link"
    refute html =~ "cancel-form"
  end

  test "no Meet link before the event exists" do
    html =
      rendered_to_string(
        ConfirmationHTML.show(%{
          booking: %{@booking | meet_url: nil},
          title: "x",
          token: "t",
          cancelled: false
        })
      )

    refute html =~ "meet-link"
  end
end
