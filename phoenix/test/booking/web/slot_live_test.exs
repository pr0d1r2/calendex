defmodule Calendex.Booking.Web.SlotLiveTest do
  use CalendexWeb.ConnCase, async: true

  import Calendex.Booking.Factory
  import Phoenix.LiveViewTest

  alias Calendex.Booking.Web.SlotLive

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

  test "reloads the page when the event type went away meanwhile", %{conn: conn} do
    assert {:error, {:redirect, %{to: "/gone"}}} =
             live_isolated(conn, SlotLive, session: %{"slug" => "gone"})
  end
end
