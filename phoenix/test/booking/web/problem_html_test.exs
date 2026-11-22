defmodule Calendex.Booking.Web.ProblemHTMLTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [rendered_to_string: 1]

  alias Calendex.Booking.Web.ProblemHTML

  test "shows the reason as #problem and links back to /" do
    html = rendered_to_string(ProblemHTML.show(%{message: "Gone & away"}))
    assert html =~ ~s(<p id="problem">Gone &amp; away</p>)
    assert html =~ ~s(<a href="/">Back to the start</a>)
  end
end
