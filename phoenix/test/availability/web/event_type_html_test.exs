defmodule Calendex.Availability.Web.EventTypeHTMLTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [rendered_to_string: 1]

  alias Calendex.Availability.EventType
  alias Calendex.Availability.Web.EventTypeHTML

  defp event_type(fields) do
    struct!(%EventType{id: 7, slug: "intro-30", name: "Intro call", duration_min: 30}, fields)
  end

  defp form(page, event_type) do
    changeset =
      event_type
      |> EventType.with_text()
      |> Ecto.Changeset.change()

    page
    |> render_page(%{flash: %{}, heading: "Heading", changeset: changeset})
    |> rendered_to_string()
  end

  defp render_page(:new, assigns), do: EventTypeHTML.new(assigns)
  defp render_page(:edit, assigns), do: EventTypeHTML.edit(assigns)

  describe "index/1" do
    setup do
      html =
        rendered_to_string(
          EventTypeHTML.index(%{
            flash: %{},
            event_types: [
              event_type(%{}),
              event_type(%{id: 8, slug: "one", duration_min: 1, active: false})
            ]
          })
        )

      %{html: html}
    end

    test "lists the event types as #event-types, rows #event-type-<id>", %{html: html} do
      assert html =~ ~s(<table id="event-types">)
      assert html =~ ~s(<tr id="event-type-7">)
    end

    test "links the new form as #new-event-type", %{html: html} do
      assert html =~ ~s(<a href="/admin/event_types/new" id="new-event-type">)
    end

    test "links each row to its edit form and its booker page", %{html: html} do
      assert html =~ ~s(href="/admin/event_types/7/edit")
      assert html =~ ~s(href="/intro-30")
    end

    test "shows duration and state", %{html: html} do
      assert html =~ "30 minutes"
      assert html =~ "1 minute<"
      assert html =~ "Active"
      assert html =~ "Inactive"
    end

    test "deletes a row with form #delete-event-type-<id>", %{html: html} do
      assert html =~ ~s(id="delete-event-type-7")
    end
  end

  describe "the form" do
    test "posts a new one to /admin/event_types" do
      html = form(:new, %EventType{})

      assert html =~
               ~r/<form[^>]*action="\/admin\/event_types"[^>]*method="post"[^>]*id="event-type-form"/

      refute html =~ "_method"
    end

    test "patches a stored one at /admin/event_types/:id" do
      html = form(:edit, event_type(%{}))
      assert html =~ ~s(action="/admin/event_types/7")
      assert html =~ ~s(name="_method" type="hidden" hidden value="patch")
    end

    test "carries every field of the reading" do
      html = form(:new, %EventType{})

      for field <-
            ~w(name slug duration_min buffer_before_min buffer_after_min min_notice_min horizon_days questions_text active),
          do: assert(html =~ ~s(name="event_type[#{field}]"))
    end

    test "fills in the stored values and the questions as text" do
      html =
        form(
          :edit,
          event_type(%{questions: [%{"key" => "topic", "label" => "Topic", "required" => true}]})
        )

      assert html =~ ~s(value="intro-30")
      assert html =~ "Topic *</textarea>"
      assert html =~ ~s(value="60")
    end

    test "checks active for an active one, not for an inactive one" do
      assert form(:edit, event_type(%{})) =~ ~r/type="checkbox"[^>]*checked/
      refute form(:edit, event_type(%{active: false})) =~ ~r/type="checkbox"[^>]*checked/
    end

    test "sends active false when unchecked" do
      assert form(:new, %EventType{}) =~
               ~s(<input type="hidden" name="event_type[active]" value="false">)
    end

    test "carries the CSRF token" do
      assert form(:new, %EventType{}) =~ ~s(name="_csrf_token")
    end
  end

  test "labels every field the form names" do
    assert EventTypeHTML.labels().duration_min == "Duration (minutes)"
    assert map_size(EventTypeHTML.labels()) == 10
  end
end
