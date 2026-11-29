defmodule Calendex.Auth.RequireOwnerTest do
  use ExUnit.Case, async: true

  import Phoenix.ConnTest
  import Plug.Conn

  alias Calendex.Auth
  alias Calendex.Auth.RequireOwner
  alias Phoenix.LiveView.Socket

  # An admin LiveView behind the guard, as later nodes write them.
  defmodule AdminLive do
    use Phoenix.LiveView

    on_mount RequireOwner

    @impl Phoenix.LiveView
    def render(assigns), do: ~H"<p>admin page</p>"
  end

  # The owner's session, signed in 14 days ago (.:V11).
  defp stale_session do
    DateTime.utc_now()
    |> DateTime.add(-14, :day)
    |> Auth.session()
  end

  defp guarded(session) do
    build_conn()
    |> init_test_session(session)
    |> RequireOwner.call(RequireOwner.init([]))
  end

  # The first, HTTP render of AdminLive, as the router would serve it.
  defp live_page(session) do
    build_conn()
    |> init_test_session(session)
    |> put_private(:phoenix_endpoint, CalendexWeb.Endpoint)
    |> Phoenix.Controller.put_format("html")
    |> Phoenix.LiveView.Controller.live_render(AdminLive)
  end

  describe "the plug (auth:V2, .:V11)" do
    test "sends a request without a session to /login with 303 and halts" do
      conn = guarded(%{})
      assert {redirected_to(conn, 303), conn.halted} == {"/login", true}
    end

    test "refuses a session that is not the owner one" do
      assert redirected_to(guarded(%{"owner" => "yes"}), 303) == "/login"
    end

    test "passes the owner session on untouched" do
      conn = guarded(Auth.session())
      assert {conn.status, conn.halted} == {nil, false}
    end

    test "refuses an owner session signed in 14 days ago (.:V11)" do
      stale = stale_session()
      assert redirected_to(guarded(stale), 303) == "/login"
    end
  end

  describe "on_mount (auth:V2, .:V11)" do
    test "halts a mount without the owner session with 303 /login" do
      assert {:halt, %Socket{redirected: {:redirect, %{to: "/login", status: 303}}}} =
               RequireOwner.on_mount(:default, %{}, %{}, %Socket{})
    end

    test "continues the owner's mount" do
      socket = %Socket{}
      assert RequireOwner.on_mount(:default, %{}, Auth.session(), socket) == {:cont, socket}
    end

    test "halts a mount whose owner session is 14 days old (.:V11)" do
      stale = stale_session()
      assert {:halt, %Socket{}} = RequireOwner.on_mount(:default, %{}, stale, %Socket{})
    end

    test "answers a LiveView's HTTP render without a session with 303 /login" do
      assert redirected_to(live_page(%{}), 303) == "/login"
    end

    test "renders the LiveView for the owner" do
      assert html_response(live_page(Auth.session()), 200) =~ "admin page"
    end
  end
end
