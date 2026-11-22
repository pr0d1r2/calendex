defmodule Calendex.Calendar.HttpTest do
  use ExUnit.Case, async: true

  alias Calendex.Calendar.Error
  alias Calendex.Calendar.Google
  alias Calendex.Calendar.Http
  alias Calendex.Calendar.Http.Reply
  alias Calendex.Calendar.Http.Request

  setup do
    bypass = Bypass.open()
    url = "http://localhost:#{bypass.port}/token"
    %{bypass: bypass, url: url, form: refresh_form(url)}
  end

  defp refresh_form(url), do: Http.form(url, grant_type: "refresh_token", refresh_token: "r")

  describe "perform/2" do
    test "answers the status and the parsed fixture body", %{bypass: bypass, form: form} do
      Bypass.expect_once(bypass, "POST", "/token", &Google.reply(&1, "token"))

      assert Http.perform(form, 2_000) ==
               {:ok, %Reply{status: 200, json: Google.json("token")}}
    end

    test "sends the form with its content type", %{bypass: bypass, form: form} do
      Bypass.expect_once(bypass, "POST", "/token", fn conn ->
        {form, conn} = Google.form_body(conn)
        assert form == %{"grant_type" => "refresh_token", "refresh_token" => "r"}

        assert Plug.Conn.get_req_header(conn, "content-type") == [
                 "application/x-www-form-urlencoded"
               ]

        Google.reply(conn, "token")
      end)

      assert {:ok, %Reply{status: 200}} = Http.perform(form, 2_000)
    end

    test "sends JSON with the bearer token", %{bypass: bypass} do
      Bypass.expect_once(bypass, "PATCH", "/e", fn conn ->
        {json, conn} = Google.json_body(conn)
        assert {json, Google.bearer(conn)} == {%{"a" => 1}, "tok"}
        assert Plug.Conn.get_req_header(conn, "content-type") == ["application/json"]
        Google.reply(conn, "event")
      end)

      request =
        :patch
        |> Http.json("http://localhost:#{bypass.port}/e", %{a: 1})
        |> Http.bearer("tok")

      assert {:ok, %Reply{status: 200}} = Http.perform(request, 2_000)
    end

    test "reads an empty body as %{}", %{bypass: bypass} do
      Bypass.expect_once(bypass, "DELETE", "/e", &Plug.Conn.resp(&1, 204, ""))
      request = Http.json(:delete, "http://localhost:#{bypass.port}/e", nil)
      assert Http.perform(request, 2_000) == {:ok, %Reply{status: 204, json: %{}}}
    end

    test "gives up after the timeout (calendar:V3, .:V5)", %{bypass: bypass, form: form} do
      Bypass.stub(bypass, "POST", "/token", fn conn ->
        Process.sleep(Google.timeout() * 3)
        Google.reply(conn, "token")
      end)

      assert {:error, %Error{message: "Google unreachable", reason: :timeout}} =
               Http.perform(form, Google.timeout())

      Bypass.pass(bypass)
    end

    test "turns a refused connection into an error, keeping the cause", %{
      bypass: bypass,
      form: form
    } do
      Bypass.down(bypass)

      assert {:error, %Error{message: "Google unreachable", reason: {:failed_connect, _how}}} =
               Http.perform(form, 2_000)
    end

    test "turns a body that is not JSON into an error", %{bypass: bypass, form: form} do
      Bypass.expect_once(bypass, "POST", "/token", &Plug.Conn.resp(&1, 502, "<html>"))

      assert Http.perform(form, 2_000) ==
               {:error, %Error{message: "Google answered no JSON"}}
    end
  end

  describe "json/3" do
    test "carries a JSON body" do
      request = Http.json(:post, "http://g/x", %{a: 1})
      assert {request.content_type, request.body} == {"application/json", ~s({"a":1})}
    end

    test "sends no body when there is none" do
      assert %Request{body: nil, content_type: nil} = Http.json(:delete, "http://g/x", nil)
    end
  end

  test "bearer/2 sets the access token, replacing an earlier one" do
    request =
      :delete
      |> Http.json("http://g/x", nil)
      |> Http.bearer("old")

    assert Http.bearer(request, "new").headers == [{"authorization", "Bearer new"}]
  end

  test "form/2 posts form fields" do
    assert refresh_form("http://g/token").body == "grant_type=refresh_token&refresh_token=r"
  end

  describe "Reply.body/1" do
    test "hands out the body of a 2xx" do
      assert Reply.body(%Reply{status: 204, json: %{}}) == {:ok, %{}}
    end

    test "is an error for any other status" do
      assert Reply.body(%Reply{status: 500, json: %{}}) ==
               {:error, %Error{message: "Google answered 500"}}
    end
  end
end
