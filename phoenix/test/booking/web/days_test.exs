defmodule Calendex.Booking.Web.DaysTest do
  use ExUnit.Case, async: true

  import Phoenix.Component, only: [sigil_H: 2]
  import Phoenix.LiveViewTest, only: [rendered_to_string: 1]

  alias Calendex.Availability.Values.Offering
  alias Calendex.Booking.Web.Days
  alias Calendex.Booking.Week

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

  defp render_days(fields) do
    week =
      struct!(
        %Week{
          offering: @offering,
          tz: "Europe/Warsaw",
          first: ~D[2026-12-07],
          starts: [~U[2026-12-07 08:00:00Z]],
          google_down: false
        },
        fields
      )

    assigns = %{week: week}

    rendered_to_string(~H"""
    <Days.days week={@week} path="/intro-30" />
    """)
  end

  test "shows each slot as a submit button: start_at UTC, id slot-<unix>, local HH:MM (root §I)" do
    html = render_days([])

    assert html =~
             ~s(<button type="submit" name="start_at" value="2026-12-07T08:00:00Z" id="slot-1796630400">)

    assert html =~ "09:00"
    assert html =~ ~s(id="time-zone">Times in Europe/Warsaw)
  end

  test "has one section per date, 'No free times' on an empty one" do
    html = render_days([])
    assert html =~ ~s(id="day-2026-12-07")
    assert html =~ ~s(id="day-2026-12-13")
    assert html =~ "Monday 7 December 2026"
    assert html =~ "No free times"
  end

  test "links the weeks before and after, same tz" do
    html = render_days([])
    assert html =~ ~s(href="/intro-30?tz=Europe%2FWarsaw&amp;week=2026-11-30" id="previous-week")
    assert html =~ ~s(href="/intro-30?tz=Europe%2FWarsaw&amp;week=2026-12-14" id="next-week")
  end

  test "names the Google failure only when it happened (.:V5)" do
    refute render_days([]) =~ "google-notice"
    assert render_days(google_down: true) =~ ~s(id="google-notice")
  end

  test "link/3 is the week page URL" do
    assert Days.link("/x", ~D[2026-12-07], "UTC") == "/x?tz=UTC&week=2026-12-07"
  end
end
