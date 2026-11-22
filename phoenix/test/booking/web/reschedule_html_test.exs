defmodule Calendex.Booking.Web.RescheduleHTMLTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [rendered_to_string: 1]

  alias Calendex.Availability.Values.Offering
  alias Calendex.Booking.Web.RescheduleHTML
  alias Calendex.Booking.Week

  test "one form #reschedule-form posting start_at, the week's slots, a way back" do
    offering = %Offering{
      id: 1,
      slug: "intro-30",
      name: "Intro call",
      duration_min: 30,
      buffer_before_min: 0,
      buffer_after_min: 0,
      min_notice_min: 0,
      horizon_days: 60,
      questions: []
    }

    week = %Week{
      offering: offering,
      tz: "UTC",
      first: ~D[2026-12-07],
      starts: [~U[2026-12-07 08:00:00Z]],
      google_down: false
    }

    html = rendered_to_string(RescheduleHTML.new(%{week: week, token: "t0k"}))
    assert html =~ "Pick a new time for Intro call"
    assert html =~ ~s(href="/b/t0k" id="keep-time")
    assert html =~ ~s(action="/b/t0k/reschedule")
    assert html =~ ~s(id="reschedule-form")
    assert html =~ ~s(id="slot-1796630400")
    assert html =~ ~s(href="/b/t0k/reschedule?tz=UTC&amp;week=2026-12-14")
  end
end
