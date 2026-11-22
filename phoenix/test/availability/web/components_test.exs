defmodule Calendex.Availability.Web.ComponentsTest do
  use ExUnit.Case, async: true

  import Phoenix.Component, only: [sigil_H: 2]
  import Phoenix.LiveViewTest, only: [rendered_to_string: 1]

  alias Calendex.Availability.AvailabilityRule
  alias Calendex.Availability.Web.Components

  defp header(flash) do
    assigns = %{flash: flash, heading: "Event types"}
    rendered_to_string(~H"<Components.header heading={@heading} flash={@flash} />")
  end

  describe "header/1" do
    test "shows the heading" do
      assert header(%{}) =~ "<h1>Event types</h1>"
    end

    test "links every admin page (root §I) from #admin-nav" do
      html = header(%{})
      assert html =~ ~s(<nav id="admin-nav">)

      for href <-
            ~w(/admin /admin/event_types /admin/availability /admin/overrides /admin/calendar),
          do: assert(html =~ ~s(href="#{href}"))
    end

    test "carries the sign-out form" do
      assert header(%{}) =~ ~s(id="logout-form")
    end

    test "shows no notice by default" do
      refute header(%{}) =~ "notice"
    end

    test "shows the flash notice" do
      assert header(%{"info" => "Event type saved."}) =~ ~s(<p id="notice">Event type saved.</p>)
    end
  end

  test "titles a page after its heading" do
    assert Components.title("Event types") == "Event types - Calendex"
  end

  test "says which zone the hours are in" do
    assigns = %{zone: "Europe/Warsaw"}
    html = rendered_to_string(~H"<Components.time_zone time_zone={@zone} />")
    assert html =~ ~s(<p id="time-zone">Times are wall-clock in Europe/Warsaw.</p>)
  end

  test "renders a delete button as a POST with _method delete and the CSRF token" do
    assigns = %{action: "/admin/availability/1", id: "delete-rule-1"}
    html = rendered_to_string(~H"<Components.delete_button action={@action} id={@id} />")

    assert html =~
             ~r/<form[^>]*action="\/admin\/availability\/1"[^>]*method="post"[^>]*id="delete-rule-1"/

    assert html =~ ~s(name="_method" type="hidden" hidden value="delete")
    assert html =~ ~s(name="_csrf_token")
  end

  describe "errors/1 and messages/2" do
    setup do
      changeset =
        %{"weekday" => "9", "start_time" => "10:00", "end_time" => "09:00"}
        |> AvailabilityRule.changeset()
        |> Map.put(:action, :insert)

      %{changeset: changeset}
    end

    test "names each reason after its field label, numbers filled in", %{changeset: changeset} do
      assert Components.messages(changeset, %{weekday: "Weekday", end_time: "To"}) == [
               "Weekday must be less than or equal to 6",
               "To must be after the start time"
             ]
    end

    test "writes a reason of the whole range as it is" do
      changeset =
        Ecto.Changeset.add_error(
          %Ecto.Changeset{action: :insert},
          :base,
          "overlaps another range"
        )

      assert Components.messages(changeset, %{}) == ["overlaps another range"]
    end

    test "says nothing of a changeset no save was tried with" do
      changeset = AvailabilityRule.changeset(%{})
      assert Components.messages(changeset, %{}) == []
    end

    test "lists the reasons as #errors", %{changeset: changeset} do
      assigns = %{changeset: changeset, labels: %{weekday: "Weekday", end_time: "To"}}
      html = rendered_to_string(~H"<Components.errors changeset={@changeset} labels={@labels} />")

      assert html =~ ~s(<ul id="errors">)
      assert html =~ "<li>To must be after the start time</li>"
    end

    test "renders nothing without reasons" do
      assigns = %{changeset: AvailabilityRule.changeset(%{})}

      refute rendered_to_string(~H"<Components.errors changeset={@changeset} labels={%{}} />") =~
               "errors"
    end
  end
end
