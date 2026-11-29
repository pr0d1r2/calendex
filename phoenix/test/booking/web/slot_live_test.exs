defmodule Calendex.Booking.Web.SlotLiveTest do
  use CalendexWeb.ConnCase, async: true

  import Calendex.Booking.Factory
  import Phoenix.LiveViewTest

  alias Calendex.Booking.Web.SlotLive
  alias Calendex.Booking.Week

  setup do
    %{offering: seed()}
  end

  defp path, do: "/intro-30?week=#{Date.to_iso8601(week())}&tz=Europe/Warsaw"

  test "connects over the socket and shows the week (phoenix C3)", %{conn: conn} do
    {:ok, view, html} = live(conn, path())
    assert html =~ ~s(id="slot-#{DateTime.to_unix(first())}")
    assert has_element?(view, "#booking-form[action='/intro-30/bookings']")
    assert has_element?(view, "#booking-form input[type=hidden][name=tz][value='Europe/Warsaw']")
    assert page_title(view) == "Intro call - Calendex"
  end

  test "a slot button keeps the fields and posts the form over HTTP (phx-trigger-action)", %{
    conn: conn
  } do
    {:ok, view, _html} = live(conn, path())
    start = DateTime.to_iso8601(first())

    form =
      form(view, "#booking-form", %{"name" => "Ada", "email" => "ada@example.com"})

    rendered = render_submit(form, %{"start_at" => start})
    assert rendered =~ ~s(name="start_at" value="#{start}")
    assert rendered =~ ~s(value="Ada")

    posted = follow_trigger_action(form, conn)
    assert posted.method == "POST"
    assert posted.request_path == "/intro-30/bookings"
    assert %{"start_at" => ^start, "name" => "Ada", "tz" => "Europe/Warsaw"} = posted.params
    assert "/b/" <> _token = redirected_to(posted, 303)
  end

  test "shows a refused POST's fields and reasons from its session", %{conn: conn} do
    session = %{
      "slug" => "intro-30",
      "form" => %{"name" => "Ada", "email" => "nope", "answers" => %{}},
      "errors" => ["Email is invalid"]
    }

    {:ok, _view, html} = live_isolated(conn, SlotLive, session: session)
    assert html =~ ~s(id="errors")
    assert html =~ "Email is invalid"
    assert html =~ ~s(value="nope")
  end

  test "asks each question, marking the required ones", %{conn: conn} do
    Calendex.Availability.Factory.insert(:event_type,
      slug: "with-questions",
      questions: [%{"key" => "topic", "label" => "Topic", "required" => true}]
    )

    {:ok, _view, html} = live(conn, "/with-questions")
    assert html =~ ~s(name="answers[topic]")
    assert html =~ ~s(id="answers_topic")
    assert html =~ "(required)"
  end

  # The page view's dead render computed the week; its socket mount shows
  # that one rather than asking Google again (2 free/busy per view before).
  test "shows the week its page view packed, computing none again", %{conn: conn} do
    only = DateTime.add(first(), 90, :minute)
    offering = Calendex.Availability.event_type("intro-30")

    week = %Week{
      offering: offering,
      tz: "Europe/Warsaw",
      first: week(),
      starts: [only],
      google_down: false
    }

    session = %{
      "slug" => "intro-30",
      "tz" => "Europe/Warsaw",
      "slots" => Week.pack(week, DateTime.utc_now())
    }

    {:ok, _view, html} = live_isolated(conn, SlotLive, session: session)
    assert html =~ ~s(id="slot-#{DateTime.to_unix(only)}")
    refute html =~ ~s(id="slot-#{DateTime.to_unix(first())}")
  end

  test "computes the week anew when the packed one is stale (root C4)", %{conn: conn} do
    offering = Calendex.Availability.event_type("intro-30")

    week = %Week{
      offering: offering,
      tz: "Europe/Warsaw",
      first: week(),
      starts: [],
      google_down: false
    }

    stale = Week.pack(week, DateTime.add(DateTime.utc_now(), -60, :second))

    session = %{
      "slug" => "intro-30",
      "week" => Date.to_iso8601(week()),
      "tz" => "Europe/Warsaw",
      "slots" => stale
    }

    {:ok, _view, html} = live_isolated(conn, SlotLive, session: session)
    assert html =~ ~s(id="slot-#{DateTime.to_unix(first())}")
  end

  test "reloads the page when the event type went away meanwhile", %{conn: conn} do
    assert {:error, {:redirect, %{to: "/gone"}}} =
             live_isolated(conn, SlotLive, session: %{"slug" => "gone"})
  end
end
