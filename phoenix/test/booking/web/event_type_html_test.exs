defmodule Calendex.Booking.Web.EventTypeHTMLTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [rendered_to_string: 1]

  alias Calendex.Availability.Values.Offering
  alias Calendex.Booking.Web.EventTypeHTML

  @offering %Offering{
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

  test "lists the event types, each linking /<slug> (booking README)" do
    html = rendered_to_string(EventTypeHTML.index(%{offerings: [@offering]}))
    assert html =~ ~s(<ul id="event-types">)
    assert html =~ ~s(id="event-type-intro-30")
    assert html =~ ~s(<a href="/intro-30">Intro call</a>)
    assert html =~ "30 min"
    refute html =~ "no-event-types"
  end

  test "says there is nothing to book" do
    html = rendered_to_string(EventTypeHTML.index(%{offerings: []}))
    assert html =~ ~s(id="no-event-types")
    refute html =~ ~s(id="event-types")
  end
end
