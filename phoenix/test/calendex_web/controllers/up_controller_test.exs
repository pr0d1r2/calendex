defmodule CalendexWeb.UpControllerTest do
  use ExUnit.Case, async: true

  import Phoenix.ConnTest

  @endpoint CalendexWeb.Endpoint

  describe "GET /up (root §I, bench readiness)" do
    test "answers 200 when the database answers" do
      Calendex.DataCase.setup_sandbox(%{async: true})

      conn = get(build_conn(), "/up")

      assert response(conn, 200) == "OK"
    end

    test "answers 503 when the database does not" do
      # No sandbox connection is checked out, so the query is refused.
      conn = get(build_conn(), "/up")

      assert response(conn, 503) == "database unreachable"
    end
  end
end
