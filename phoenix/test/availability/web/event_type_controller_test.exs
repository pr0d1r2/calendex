defmodule Calendex.Availability.Web.EventTypeControllerTest do
  use CalendexWeb.ConnCase, async: true

  import Calendex.Availability.Factory

  alias Calendex.Availability.EventType
  alias Calendex.Repo

  @fields %{
    "name" => "Intro call",
    "slug" => "intro-30",
    "duration_min" => "30",
    "questions_text" => "Topic *\nCompany"
  }

  defp owner(conn), do: init_test_session(conn, Calendex.Auth.session())

  defp count, do: Repo.aggregate(EventType, :count)

  describe "without the owner session (.:V11)" do
    test "sends GET /admin/event_types to /login with 303", %{conn: conn} do
      assert redirected_to(get(conn, "/admin/event_types"), 303) == "/login"
    end

    test "sends the forms to /login too", %{conn: conn} do
      assert redirected_to(get(conn, "/admin/event_types/new"), 303) == "/login"
      event_type = insert(:event_type)
      assert redirected_to(get(conn, "/admin/event_types/#{event_type.id}/edit"), 303) == "/login"
    end

    test "creates, updates and deletes nothing", %{conn: conn} do
      post(conn, "/admin/event_types", %{"event_type" => @fields})
      event_type = insert(:event_type, duration_min: 30)

      patch(conn, "/admin/event_types/#{event_type.id}", %{
        "event_type" => %{"duration_min" => "45"}
      })

      delete(conn, "/admin/event_types/#{event_type.id}")
      assert {count(), Repo.reload!(event_type).duration_min} == {1, 30}
    end
  end

  describe "with the owner session" do
    setup %{conn: conn}, do: %{conn: owner(conn)}

    test "lists every event type, inactive too", %{conn: conn} do
      hidden = insert(:event_type, name: "Hidden", active: false)
      html = html_response(get(conn, "/admin/event_types"), 200)

      for piece <- [
            ~s(id="event-types"),
            ~s(id="event-type-#{hidden.id}"),
            "Hidden",
            ~s(id="logout-form")
          ],
          do: assert(html =~ piece)
    end

    test "shows the new form", %{conn: conn} do
      html = html_response(get(conn, "/admin/event_types/new"), 200)
      assert html =~ ~s(id="event-type-form")
      assert html =~ ~r{<title[^>]*>New event type - Calendex</title>}
    end

    test "creates one and goes back to the list with 303", %{conn: conn} do
      answer = post(conn, "/admin/event_types", %{"event_type" => @fields})
      assert redirected_to(answer, 303) == "/admin/event_types"
    end

    test "stores what the form sent", %{conn: conn} do
      post(conn, "/admin/event_types", %{"event_type" => @fields})

      stored =
        EventType
        |> Repo.one!()
        |> EventType.with_text()

      assert {stored.slug, stored.questions_text} == {"intro-30", "Topic *\nCompany"}
    end

    test "says it saved", %{conn: conn} do
      answer = post(conn, "/admin/event_types", %{"event_type" => @fields})
      html = html_response(get(recycle(answer), "/admin/event_types"), 200)
      assert html =~ ~s(<p id="notice">Event type saved.</p>)
    end

    test "refuses an invalid one with 422 and the form again (availability:V1)", %{conn: conn} do
      params = Map.merge(@fields, %{"slug" => "Intro 30", "duration_min" => "4"})
      html = html_response(post(conn, "/admin/event_types", %{"event_type" => params}), 422)
      assert html =~ ~s(id="errors")
      assert html =~ ~s(id="event-type-form")
      assert html =~ "Slug has invalid format"
      assert html =~ "Duration (minutes) must be greater than or equal to 5"
      assert html =~ ~s(value="Intro 30")
    end

    test "refuses a slug already taken (availability:V1)", %{conn: conn} do
      insert(:event_type, slug: "intro-30")
      answer = post(conn, "/admin/event_types", %{"event_type" => @fields})
      assert {html_response(answer, 422) =~ "Slug has already been taken", count()} == {true, 1}
    end

    test "answers 400 without the event_type fields", %{conn: conn} do
      assert_error_sent 400, fn -> post(conn, "/admin/event_types", %{"name" => "x"}) end
    end

    test "shows the edit form filled in", %{conn: conn} do
      event_type =
        insert(:event_type,
          slug: "intro-30",
          questions: [%{"key" => "a", "label" => "A", "required" => true}]
        )

      html = html_response(get(conn, "/admin/event_types/#{event_type.id}/edit"), 200)
      assert html =~ ~s(value="intro-30")
      assert html =~ "A *</textarea>"
      assert html =~ ~s(name="_method" type="hidden" hidden value="patch")
      assert html =~ "<h1>Edit Intro call</h1>"
    end

    test "updates one and goes back to the list with 303", %{conn: conn} do
      event_type = insert(:event_type)

      answer =
        patch(conn, "/admin/event_types/#{event_type.id}", %{
          "event_type" => %{"duration_min" => "45", "active" => "false"}
        })

      stored = Repo.reload!(event_type)

      assert {redirected_to(answer, 303), stored.duration_min, stored.active} ==
               {"/admin/event_types", 45, false}
    end

    test "refuses an invalid update with 422, keeping the stored one and its name", %{conn: conn} do
      event_type = insert(:event_type, name: "Intro call")
      params = %{"event_type" => %{"duration_min" => "481", "name" => "Renamed"}}
      html = html_response(patch(conn, "/admin/event_types/#{event_type.id}", params), 422)
      assert html =~ "<h1>Edit Intro call</h1>"
      assert Repo.reload!(event_type).duration_min == 30
    end

    test "deletes one and goes back to the list with 303", %{conn: conn} do
      event_type = insert(:event_type)
      answer = delete(conn, "/admin/event_types/#{event_type.id}")
      assert {redirected_to(answer, 303), count()} == {"/admin/event_types", 0}
      html = html_response(get(recycle(answer), "/admin/event_types"), 200)
      assert html =~ "Event type deleted."
    end

    test "answers 404 for an unknown one", %{conn: conn} do
      assert_error_sent 404, fn -> get(conn, "/admin/event_types/0/edit") end
    end

    # phoenix_ecto answers an id that is no integer with 400 (Rails: 404);
    # the stack default, as the CSRF 403 (availability README).
    test "answers 400 for an id that is no integer", %{conn: conn} do
      assert_error_sent 400, fn -> get(conn, "/admin/event_types/nope/edit") end
    end
  end

  describe "CSRF (.:V11)" do
    test "refuses a POST without the token with Plug's 403 and creates nothing", %{conn: conn} do
      conn =
        conn
        |> owner()
        |> put_private(:plug_skip_csrf_protection, false)

      assert_error_sent 403, fn ->
        post(conn, "/admin/event_types", %{"event_type" => @fields})
      end

      assert count() == 0
    end
  end
end
