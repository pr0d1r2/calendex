defmodule Calendex.Calendar.HttpTest do
  # Not async: one test suspends the profile's httpc manager, which every
  # calendar call goes through, and V4 and V5 count what the server sees.
  use ExUnit.Case, async: false

  alias Calendex.Calendar.Error
  alias Calendex.Calendar.Google
  alias Calendex.Calendar.Http
  alias Calendex.Calendar.Http.Reply
  alias Calendex.Calendar.Http.Request

  @patient Google.patient()

  setup do
    bypass = Bypass.open()
    url = "http://localhost:#{bypass.port}/token"
    %{bypass: bypass, url: url, form: refresh_form(url)}
  end

  defp refresh_form(url), do: Http.form(url, grant_type: "refresh_token", refresh_token: "r")

  describe "perform/2" do
    test "answers the status and the parsed fixture body", %{bypass: bypass, form: form} do
      Bypass.expect_once(bypass, "POST", "/token", &Google.reply(&1, "token"))

      assert Http.perform(form, @patient) ==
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

      assert {:ok, %Reply{status: 200}} = Http.perform(form, @patient)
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

      assert {:ok, %Reply{status: 200}} = Http.perform(request, @patient)
    end

    test "reads an empty body as %{}", %{bypass: bypass} do
      Bypass.expect_once(bypass, "DELETE", "/e", &Plug.Conn.resp(&1, 204, ""))
      request = Http.json(:delete, "http://localhost:#{bypass.port}/e", nil)
      assert Http.perform(request, @patient) == {:ok, %Reply{status: 204, json: %{}}}
    end

    test "gives up after the timeout (calendar:V3, .:V5)", %{bypass: bypass, form: form} do
      Bypass.stub(bypass, "POST", "/token", Google.hold(self(), "token"))

      assert {:error, %Error{message: "Google unreachable", reason: :timeout}} =
               Http.perform(form, Google.timeout())

      Google.release()
      Bypass.pass(bypass)
    end

    # httpc's sync caller waits `timeout` only once the profile's manager
    # took the request, and it asks the manager with no timeout at all: a
    # busy manager held a call past any deadline (phoenix/lib/calendar B3).
    test "gives up after the timeout even before httpc takes the request (.:V5)", %{
      form: form
    } do
      manager = :httpc_calendex_calendar
      :ok = :sys.suspend(manager)
      on_exit(fn -> :sys.resume(manager) end)

      call = Task.async(fn -> Http.perform(form, Google.timeout()) end)

      assert {:ok, {:error, %Error{message: "Google unreachable", reason: :timeout}}} =
               Task.yield(call, 10 * Google.timeout())
    end

    test "turns a refused connection into an error, keeping the cause", %{
      bypass: bypass,
      form: form
    } do
      Bypass.down(bypass)

      assert {:error, %Error{message: "Google unreachable", reason: {:failed_connect, _how}}} =
               Http.perform(form, @patient)
    end

    # httpc's default profile queues a call behind one in flight on a
    # keep-alive connection, up to 5 deep: 6 calls of 150 ms take 900 ms
    # (phoenix/lib/calendar B1). Structural, not timed: all 8 calls reach
    # the server while every one of them is still held.
    test "never queues a call behind another in flight (calendar:V4)", %{
      bypass: bypass,
      form: form
    } do
      Bypass.stub(bypass, "POST", "/token", &Google.reply(&1, "token"))

      # The first call leaves an idle keep-alive connection behind.
      assert {:ok, %Reply{status: 200}} = Http.perform(form, @patient)

      Bypass.stub(bypass, "POST", "/token", Google.hold(self(), "token"))
      calls = Enum.map(1..8, fn _call -> Task.async(fn -> Http.perform(form, @patient) end) end)

      held =
        Enum.map(1..8, fn _call ->
          assert_receive {:held, pid}, @patient
          pid
        end)

      Enum.each(held, &send(&1, :release))

      replies = Task.await_many(calls, @patient)
      assert Enum.all?(replies, &match?({:ok, %Reply{status: 200}}, &1))
    end

    # httpc's max_sessions is 2 by default: once 2 connections are open
    # and all busy, it sends further calls with `connection: close`, so
    # under load nearly every call dialled anew and the fake Google held
    # ~15,700 sockets in TIME_WAIT at 800/s (phoenix/lib/calendar B2).
    # Each dial is a new client port. The first wave is smaller: with
    # equal waves every call finds an idle connection, and the default
    # profile passes too (8 + 3 × 24 = 80 dials here). httpc answers a
    # call before it marks the connection idle, so a loaded machine dials
    # a few more: 48 leaves that slack and still refuses the default.
    test "reuses its connections under concurrent calls (calendar:V5)", %{
      bypass: bypass,
      form: form
    } do
      test = self()

      Bypass.stub(bypass, "POST", "/token", fn conn ->
        send(test, {:port, Plug.Conn.get_peer_data(conn).port})
        Process.sleep(50)
        Google.reply(conn, "token")
      end)

      waves = [8, 32, 32, 32]

      for calls <- waves do
        1..calls
        |> Task.async_stream(fn _call -> Http.perform(form, @patient) end, max_concurrency: calls)
        |> Enum.each(fn {:ok, reply} -> assert {:ok, %Reply{status: 200}} = reply end)
      end

      ports =
        for _call <- 1..Enum.sum(waves) do
          assert_receive {:port, port}
          port
        end

      assert length(Enum.uniq(ports)) <= 48
    end

    test "turns a body that is not JSON into an error", %{bypass: bypass, form: form} do
      Bypass.expect_once(bypass, "POST", "/token", &Plug.Conn.resp(&1, 502, "<html>"))

      assert Http.perform(form, @patient) ==
               {:error, %Error{message: "Google answered no JSON"}}
    end
  end

  describe "start_profile/0" do
    test "is idempotent, never queues and keeps its connections (calendar:V4, V5)" do
      assert Http.start_profile() == :ok

      assert :httpc.get_options([:max_keep_alive_length, :max_sessions], :calendex_calendar) ==
               {:ok, [max_keep_alive_length: 0, max_sessions: 1_000]}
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
               {:error, %Error{message: "Google answered 500", reason: {:status, 500}}}
    end
  end
end
