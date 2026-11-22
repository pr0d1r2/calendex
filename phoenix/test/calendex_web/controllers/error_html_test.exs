defmodule CalendexWeb.ErrorHTMLTest do
  use ExUnit.Case, async: true

  import Phoenix.Template, only: [render_to_string: 4]

  test "renders a 404 as its status text" do
    assert render_to_string(CalendexWeb.ErrorHTML, "404", "html", []) == "Not Found"
  end

  test "renders a 500 as its status text" do
    assert render_to_string(CalendexWeb.ErrorHTML, "500", "html", []) == "Internal Server Error"
  end
end
