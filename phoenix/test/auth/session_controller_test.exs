defmodule Calendex.Auth.SessionControllerTest do
  use CalendexWeb.ConnCase, async: true
  use Oban.Testing, repo: Calendex.Repo

  import Swoosh.TestAssertions

  alias Calendex.Auth.LoginToken
  alias Calendex.Auth.MagicLinkJob

  @owner "owner@example.com"

  # POSTs /login with that address and runs the job it enqueued.
  defp ask(conn, email) do
    answer = post(conn, "/login", %{"email" => email})
    Oban.drain_queue(queue: :auth_magic_link)
    answer
  end

  # The /login/:token path of the magic link mailed just now.
  defp mailed_path do
    assert_received {:email, %Swoosh.Email{text_body: body}}
    [path] = Regex.run(~r{/login/[A-Za-z0-9_-]+}, body)
    path
  end

  defp notice(conn), do: Phoenix.Flash.get(conn.assigns.flash, :info)

  # Signs the owner in through the form and the mailed link, as a browser does.
  defp sign_in(conn) do
    asked = ask(conn, @owner)
    get(asked, mailed_path())
  end

  # The next request from this browser, with CSRF checked as in production
  # (Phoenix.ConnTest skips it by default).
  defp checked(conn) do
    conn
    |> recycle()
    |> put_private(:plug_skip_csrf_protection, false)
  end

  defp login_page(conn) do
    page = get(conn, "/login")
    {page, html_response(page, 200)}
  end

  defp captured(html, regex) do
    [_match, value] = Regex.run(regex, html)
    value
  end

  describe "GET /login" do
    test "shows the email form", %{conn: conn} do
      {_page, html} = login_page(conn)
      assert html =~ ~s(id="login-form")
      assert html =~ ~s(id="email")
      assert html =~ ~s(name="email")
      assert html =~ ~r{<title[^>]*>Sign in - Calendex</title>}
    end

    test "shows no notice unasked", %{conn: conn} do
      {_page, html} = login_page(conn)
      refute html =~ "login-notice"
    end
  end

  describe "POST /login" do
    test "sends the owner back to /login with 303", %{conn: conn} do
      answer = ask(conn, @owner)
      assert redirected_to(answer, 303) == "/login"
    end

    test "answers any other address the same (.:V9)", %{conn: conn} do
      owner = ask(conn, @owner)
      stranger = ask(build_conn(), "stranger@example.com")

      assert {stranger.status, redirected_to(stranger, 303), notice(stranger)} ==
               {owner.status, redirected_to(owner, 303), notice(owner)}
    end

    test "mails the owner a link", %{conn: conn} do
      ask(conn, @owner)
      assert_email_sent(to: [{"", @owner}])
    end

    test "mails no one for another address (.:V9)", %{conn: conn} do
      ask(conn, "stranger@example.com")
      assert_no_email_sent()
    end

    test "leaves the decision to the job, enqueued for every address", %{conn: conn} do
      post(conn, "/login", %{"email" => "stranger@example.com"})
      assert_enqueued(worker: MagicLinkJob, args: %{"email" => "stranger@example.com"})
    end

    test "answers the same without an email field", %{conn: conn} do
      answer = post(conn, "/login", %{})
      assert redirected_to(answer, 303) == "/login"
      assert_enqueued(worker: MagicLinkJob, args: %{"email" => ""})
    end

    test "answers the same for an email that is not a string", %{conn: conn} do
      answer = post(conn, "/login", %{"email" => %{"a" => @owner}})
      assert redirected_to(answer, 303) == "/login"
      assert_enqueued(worker: MagicLinkJob, args: %{"email" => ""})
    end

    test "shows the sent notice on the page it redirects to", %{conn: conn} do
      asked = ask(conn, "stranger@example.com")
      {_page, html} = login_page(asked)
      assert html =~ ~s(<p id="login-notice">If that is the owner&#39;s address)
    end
  end

  describe "GET /login/:token" do
    test "signs the owner in and sends them to /admin with 303", %{conn: conn} do
      signed_in = sign_in(conn)
      assert redirected_to(signed_in, 303) == "/admin"
      session = get_session(signed_in)
      assert Calendex.Auth.owner?(session)
    end

    # .:V11: the session carries its sign-in time, and the cookie ends
    # with it, 14 days on.
    test "keeps the sign-in time, the cookie living 14 days (.:V11)", %{conn: conn} do
      signed_in = sign_in(conn)
      at = get_session(signed_in, "owner")
      assert_in_delta at, System.os_time(:second), 60
      [cookie] = get_resp_header(signed_in, "set-cookie")
      assert cookie =~ "max-age=1209600"
    end

    test "starts a fresh session, dropping what was there", %{conn: conn} do
      planted = init_test_session(conn, %{"planted" => "x"})
      signed_in = sign_in(planted)
      assert get_session(signed_in, "planted") == nil
    end

    test "works once (auth:V1)", %{conn: conn} do
      ask(conn, @owner)
      path = mailed_path()
      get(build_conn(), path)
      again = get(build_conn(), path)
      assert {again.status, get_session(again, "owner")} == {410, nil}
    end

    test "refuses a link 15 minutes old", %{conn: conn} do
      issued = DateTime.add(DateTime.utc_now(), -15, :minute)
      answer = get(conn, "/login/" <> LoginToken.issue(issued))
      assert html_response(answer, 410)
    end

    test "refuses an unknown token with the form to ask again", %{conn: conn} do
      answer = get(conn, "/login/nope")
      html = html_response(answer, 410)
      assert html =~ ~s(id="login-form")
      assert html =~ "Ask for a new one."
    end
  end

  describe "POST /logout" do
    test "ends the owner session and sends them to /login with 303", %{conn: conn} do
      signed_in = sign_in(conn)
      out = post(signed_in, "/logout")
      assert redirected_to(out, 303) == "/login"
      assert get_session(out, "owner") == nil
    end

    test "answers the same without a session", %{conn: conn} do
      out = post(conn, "/logout")
      assert redirected_to(out, 303) == "/login"
    end
  end

  # .:V11, auth:V2: Plug.CSRFProtection's refusal, 403, is the stack
  # default (Rails answers its own default, 422).
  describe "CSRF (auth:V2, .:V11)" do
    test "refuses POST /logout without a token, keeping the session", %{conn: conn} do
      signed_in = sign_in(conn)
      forged = checked(signed_in)

      {403, headers, _body} = assert_error_sent(403, fn -> post(forged, "/logout") end)

      refute List.keymember?(headers, "set-cookie", 0)
      {page, _html} = login_page(signed_in)
      session = get_session(page)
      assert Calendex.Auth.owner?(session)
    end

    test "refuses POST /login without a token and enqueues no mail", %{conn: conn} do
      forged = checked(conn)
      assert_error_sent(403, fn -> post(forged, "/login", %{"email" => @owner}) end)
      refute_enqueued(worker: MagicLinkJob)
    end

    test "accepts POST /login with the form token", %{conn: conn} do
      {page, html} = login_page(conn)
      token = captured(html, ~r/name="_csrf_token"[^>]* value="([^"]+)"/)
      answer = post(checked(page), "/login", %{"email" => @owner, "_csrf_token" => token})
      assert redirected_to(answer, 303) == "/login"
    end

    test "accepts POST /logout with the page meta token as X-CSRF-Token", %{conn: conn} do
      signed_in = sign_in(conn)
      {page, html} = login_page(signed_in)
      token = captured(html, ~r/name="csrf-token" content="([^"]+)"/)

      out =
        page
        |> checked()
        |> put_req_header("x-csrf-token", token)
        |> post("/logout")

      assert {redirected_to(out, 303), get_session(out, "owner")} == {"/login", nil}
    end
  end
end
