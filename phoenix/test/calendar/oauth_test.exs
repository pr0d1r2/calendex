defmodule Calendex.Calendar.OauthTest do
  use ExUnit.Case, async: true

  alias Calendex.Calendar.Error
  alias Calendex.Calendar.Google
  alias Calendex.Calendar.Oauth

  @client %{"client_id" => "calendex-local", "client_secret" => "calendex-local-secret"}
  @redirect "http://localhost:3102/oauth/callback"

  defp query(url) do
    url
    |> URI.parse()
    |> Map.fetch!(:query)
    |> URI.decode_query()
  end

  # Expects one token grant with these fields plus the client's.
  defp grant(bypass, fields) do
    Bypass.expect_once(bypass, "POST", "/token", fn conn ->
      {form, conn} = Google.form_body(conn)
      assert form == Map.merge(@client, fields)
      Google.reply(conn, "token")
    end)
  end

  describe "authorize_url/2" do
    test "points at the fake authorize endpoint" do
      url = Oauth.authorize_url("s")
      assert String.starts_with?(url, "http://localhost:3110/o/oauth2/v2/auth?")
    end

    test "asks for offline calendar access with this server as redirect" do
      expected =
        Map.new(Oauth.authorize_params(), fn {key, value} -> {Atom.to_string(key), value} end)

      mine = %{"client_id" => "calendex-local", "redirect_uri" => @redirect, "state" => "st/1"}
      assert query(Oauth.authorize_url("st/1")) == Map.merge(expected, mine)
    end

    test "asks both calendar scopes, a code, offline access and consent every time" do
      assert Oauth.authorize_params() == [
               access_type: "offline",
               prompt: "consent",
               response_type: "code",
               scope:
                 "https://www.googleapis.com/auth/calendar.events https://www.googleapis.com/auth/calendar.freebusy"
             ]
    end

    test "passes a login hint on" do
      assert query(Oauth.authorize_url("s", "expired"))["login_hint"] == "expired"
    end
  end

  describe "with Google at a Bypass" do
    setup do
      %{bypass: Google.open()}
    end

    test "exchange/1 trades the code for the token fixture", %{bypass: bypass} do
      grant(bypass, %{
        "grant_type" => "authorization_code",
        "code" => "fake-code",
        "redirect_uri" => @redirect
      })

      assert Oauth.exchange("fake-code") == {:ok, Google.json("token")}
    end

    test "exchange/1 is an error for a refused code", %{bypass: bypass} do
      Bypass.expect_once(
        bypass,
        "POST",
        "/token",
        &Plug.Conn.resp(&1, 400, ~s({"error":"invalid_grant"}))
      )

      assert Oauth.exchange("bad") ==
               {:error, %Error{message: "Google answered 400", reason: {:status, 400}}}
    end

    test "exchange/1 is an error for a token answer that is not an object", %{bypass: bypass} do
      Bypass.expect_once(bypass, "POST", "/token", &Plug.Conn.resp(&1, 200, "[]"))
      assert Oauth.exchange("fake-code") == {:error, %Error{message: "Google answered no token"}}
    end

    test "exchange/1 is an error when Google is down", %{bypass: bypass} do
      Bypass.down(bypass)
      assert {:error, %Error{message: "Google unreachable"}} = Oauth.exchange("fake-code")
    end

    test "refresh/1 trades the refresh token for a fresh access token (calendar:V2)", %{
      bypass: bypass
    } do
      grant(bypass, %{"grant_type" => "refresh_token", "refresh_token" => "1//r"})
      assert Oauth.refresh("1//r") == {:ok, Google.json("token")}
    end

    test "revoke/1 posts the token to /revoke", %{bypass: bypass} do
      Bypass.expect_once(bypass, "POST", "/revoke", fn conn ->
        {form, conn} = Google.form_body(conn)
        assert form == %{"token" => "1//r"}
        Plug.Conn.resp(conn, 200, "")
      end)

      assert Oauth.revoke("1//r") == {:ok, %{}}
    end
  end
end
