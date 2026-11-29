defmodule Calendex.Calendar.ConnectionControllerTest do
  use CalendexWeb.ConnCase, async: true

  import Calendex.Calendar.Factory

  alias Calendex.Calendar
  alias Calendex.Calendar.ConnectionController
  alias Calendex.Calendar.Credential
  alias Calendex.Calendar.Google

  # The owner's session, signed in now (.:V11).
  defp owner, do: Calendex.Auth.session()
  defp issued, do: Map.put(owner(), "calendar_oauth_state", "st-1")

  setup %{conn: conn} do
    %{conn: conn, bypass: Google.open()}
  end

  defp as(conn, session), do: init_test_session(conn, session)

  defp redirect_query(conn) do
    [location] = get_resp_header(conn, "location")

    location
    |> URI.parse()
    |> Map.fetch!(:query)
    |> URI.decode_query()
  end

  defp callback(conn, state),
    do: get(as(conn, issued()), "/oauth/callback", %{code: "fake-code", state: state})

  defp flash(conn, kind), do: Phoenix.Flash.get(conn.assigns.flash, kind)

  defp exchange(bypass),
    do: Bypass.expect_once(bypass, "POST", "/token", &Google.reply(&1, "token"))

  test "keeps the issued state under the Rails session key" do
    assert ConnectionController.state_key() == "calendar_oauth_state"
  end

  describe "without the owner session (.:V11)" do
    test "sends /admin/calendar to /login with 303", %{conn: conn} do
      assert redirected_to(get(conn, "/admin/calendar"), 303) == "/login"
    end

    test "sends the callback to /login and stores nothing", %{conn: conn} do
      conn =
        get(as(conn, %{"calendar_oauth_state" => "st-1"}), "/oauth/callback", %{
          code: "fake-code",
          state: "st-1"
        })

      assert {redirected_to(conn, 303), Calendar.connected?()} == {"/login", false}
    end

    test "keeps the tokens on a disconnect", %{conn: conn} do
      insert(:calendar_credential)
      post(conn, "/admin/calendar/disconnect")
      assert Calendar.connected?()
    end
  end

  describe "GET /admin/calendar" do
    test "shows the connect link while disconnected", %{conn: conn} do
      html = html_response(get(as(conn, owner()), "/admin/calendar"), 200)
      assert html =~ ~s(id="calendar-connect")
      assert html =~ ~s(data-connected="false")
      assert html =~ ~s(id="logout-form")
      assert html =~ ~r{<title[^>]*>Calendar - Calendex</title>}
    end

    test "shows the disconnect form while connected", %{conn: conn} do
      insert(:calendar_credential)
      html = html_response(get(as(conn, owner()), "/admin/calendar"), 200)
      assert html =~ ~s(id="calendar-disconnect-form")
      assert html =~ ~s(data-connected="true")
    end
  end

  describe "GET /admin/calendar/connect" do
    setup %{conn: conn} do
      %{answer: get(as(conn, owner()), "/admin/calendar/connect")}
    end

    test "redirects 302 to the fake authorize endpoint", %{answer: answer} do
      assert redirected_to(answer, 302) =~ ~r{\Ahttp://localhost:\d+/o/oauth2/v2/auth\?}
    end

    test "binds a random state of 256 bits to the session (.:V10)", %{answer: answer} do
      state = redirect_query(answer)["state"]
      assert state == get_session(answer, "calendar_oauth_state")
      assert state =~ ~r/\A[\w-]{43}\z/
    end

    test "asks a new state each time", %{conn: conn, answer: answer} do
      again = get(as(conn, owner()), "/admin/calendar/connect")

      refute get_session(again, "calendar_oauth_state") ==
               get_session(answer, "calendar_oauth_state")
    end

    test "sends no login hint unless asked", %{answer: answer} do
      query = redirect_query(answer)
      refute Map.has_key?(query, "login_hint")
    end

    test "passes a login hint on, so the fake Google issues an expired token", %{conn: conn} do
      answer = get(as(conn, owner()), "/admin/calendar/connect", %{login_hint: "expired"})
      assert redirect_query(answer)["login_hint"] == "expired"
    end
  end

  describe "GET /oauth/callback" do
    test "stores the exchanged tokens and answers 303 /admin/calendar", %{
      conn: conn,
      bypass: bypass
    } do
      exchange(bypass)
      answer = callback(conn, "st-1")

      assert {redirected_to(answer, 303), Credential.current().refresh_token,
              flash(answer, :notice)} ==
               {"/admin/calendar", "1//fake-refresh-token", "Google Calendar connected."}
    end

    test "uses the state up", %{conn: conn, bypass: bypass} do
      exchange(bypass)
      assert get_session(callback(conn, "st-1"), "calendar_oauth_state") == nil
    end

    test "refuses another state with 400, never exchanging the code (calendar:V1)", %{conn: conn} do
      answer = callback(conn, "st-2")
      html = html_response(answer, 400)
      assert html =~ ~s(id="calendar-alert")
      assert html =~ "did not start from this session"
      assert {Calendar.connected?(), get_session(answer, "calendar_oauth_state")} == {false, nil}
    end

    test "refuses a state this session never issued", %{conn: conn} do
      answer = get(as(conn, owner()), "/oauth/callback", %{code: "fake-code", state: ""})
      assert {answer.status, Calendar.connected?()} == {400, false}
    end

    test "refuses a callback without a state", %{conn: conn} do
      assert get(as(conn, issued()), "/oauth/callback", %{code: "fake-code"}).status == 400
    end

    test "stores nothing and says so, when the exchange fails", %{conn: conn, bypass: bypass} do
      Bypass.expect_once(
        bypass,
        "POST",
        "/token",
        &Plug.Conn.resp(&1, 400, ~s({"error":"invalid_grant"}))
      )

      answer = callback(conn, "st-1")

      assert {redirected_to(answer, 303), flash(answer, :alert), Calendar.connected?()} ==
               {"/admin/calendar", "Google did not connect the calendar. Try again.", false}
    end

    test "stores nothing when Google sends no refresh token", %{conn: conn, bypass: bypass} do
      Bypass.expect_once(
        bypass,
        "POST",
        "/token",
        &Plug.Conn.resp(&1, 200, ~s({"access_token":"a","expires_in":3599}))
      )

      answer = callback(conn, "st-1")
      assert {answer.status, Calendar.connected?()} == {303, false}
    end

    test "exchanges an empty code when the callback carries none", %{conn: conn, bypass: bypass} do
      Bypass.expect_once(bypass, "POST", "/token", fn conn ->
        {form, conn} = Google.form_body(conn)
        assert form["code"] == ""
        Plug.Conn.resp(conn, 400, ~s({"error":"invalid_grant"}))
      end)

      assert get(as(conn, issued()), "/oauth/callback", %{state: "st-1"}).status == 303
    end

    test "shows the flash it left on the calendar page", %{conn: conn, bypass: bypass} do
      exchange(bypass)
      answer = callback(conn, "st-1")
      html = html_response(get(recycle(answer), "/admin/calendar"), 200)
      assert html =~ ~s(<p id="calendar-notice">Google Calendar connected.</p>)
    end
  end

  describe "POST /admin/calendar/disconnect" do
    setup do
      insert(:calendar_credential)
      :ok
    end

    test "revokes the refresh token, forgets the tokens, answers 303", %{
      conn: conn,
      bypass: bypass
    } do
      Bypass.expect_once(bypass, "POST", "/revoke", fn conn ->
        {form, conn} = Google.form_body(conn)
        assert form == %{"token" => "1//fake-refresh-token"}
        Plug.Conn.resp(conn, 200, "")
      end)

      answer = post(as(conn, owner()), "/admin/calendar/disconnect")

      assert {redirected_to(answer, 303), flash(answer, :notice), Calendar.connected?()} ==
               {"/admin/calendar", "Google Calendar disconnected.", false}
    end

    test "forgets the tokens even when Google cannot revoke", %{conn: conn, bypass: bypass} do
      Bypass.down(bypass)
      answer = post(as(conn, owner()), "/admin/calendar/disconnect")
      assert {answer.status, Calendar.connected?()} == {303, false}
    end

    test "is refused without a CSRF token (.:V11)", %{conn: conn} do
      conn =
        conn
        |> as(owner())
        |> put_private(:plug_skip_csrf_protection, false)

      assert_error_sent 403, fn -> post(conn, "/admin/calendar/disconnect") end
      assert Calendar.connected?()
    end
  end

  test "a disconnect while disconnected asks Google nothing and answers 303", %{conn: conn} do
    assert redirected_to(post(as(conn, owner()), "/admin/calendar/disconnect"), 303) ==
             "/admin/calendar"
  end
end
