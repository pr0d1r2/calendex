defmodule CalendexWeb.LayoutsTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [rendered_to_string: 1]

  test "wraps a page in the document that loads the LiveView client" do
    html =
      rendered_to_string(
        CalendexWeb.Layouts.root(%{inner_content: "page body", page_title: "Book"})
      )

    assert html =~ ~s(<html lang="en">)
    assert html =~ ">Book</title>"
    assert html =~ ~s(name="csrf-token")
    assert html =~ ~s(src="/vendor/phoenix_live_view.min.js")
    assert html =~ "page body"
  end
end
