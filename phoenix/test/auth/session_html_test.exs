defmodule Calendex.Auth.SessionHTMLTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [rendered_to_string: 1]

  alias Calendex.Auth.SessionHTML

  defp render(notice), do: rendered_to_string(SessionHTML.new(%{notice: notice}))

  test "posts the email field to /login from the form ids every build shares (.:V1)" do
    html = render(nil)
    assert html =~ ~r/<form[^>]*action="\/login"[^>]*method="post"[^>]*id="login-form"/
    assert html =~ ~s(<input type="email" name="email" id="email" required)
    assert html =~ ~s(name="_csrf_token")
  end

  test "shows the notice it is given" do
    assert render("Ask for a new one.") =~ ~s(<p id="login-notice">Ask for a new one.</p>)
  end

  test "shows no notice without one" do
    refute render(nil) =~ "login-notice"
  end
end
