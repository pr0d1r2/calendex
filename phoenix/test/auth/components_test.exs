defmodule Calendex.Auth.ComponentsTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [rendered_to_string: 1]

  alias Calendex.Auth.Components

  test "posts to /logout as form logout-form, with the CSRF token (.:V1, .:V11)" do
    html = rendered_to_string(Components.logout_form(%{}))
    assert html =~ ~r/<form[^>]*action="\/logout"[^>]*method="post"[^>]*id="logout-form"/
    assert html =~ ~s(name="_csrf_token")
    assert html =~ ~s(<button type="submit">Sign out</button>)
  end
end
