defmodule Calendex.Calendar.CallTest do
  use Calendex.DataCase, async: true

  import Calendex.Calendar.Factory

  alias Calendex.Calendar.Call
  alias Calendex.Calendar.Credential
  alias Calendex.Calendar.Error
  alias Calendex.Calendar.Google

  @path "/calendar/v3/freeBusy"

  setup do
    credential = insert(:calendar_credential, access_token: "ya29.good", refresh_token: "1//r")
    %{bypass: Google.open(), credential: credential}
  end

  # freeBusy answers that fixture and status to each access token; any
  # other token fails the test.
  defp free_busy(bypass, answers) do
    Bypass.expect(bypass, "POST", @path, fn conn ->
      token = Google.bearer(conn)
      {fixture, status} = Map.fetch!(answers, token)
      Google.reply(conn, fixture, status)
    end)
  end

  # Expects token grants; each one sends :refreshed to the test.
  defp refresh(bypass, answer \\ &Google.reply(&1, "token")) do
    test = self()

    Bypass.expect(bypass, "POST", "/token", fn conn ->
      send(test, :refreshed)
      answer.(conn)
    end)
  end

  defp ask(credential), do: Call.request(credential, :post, "/freeBusy", %{})

  test "answers the 2xx JSON, sent with the access token", %{
    bypass: bypass,
    credential: credential
  } do
    free_busy(bypass, %{"ya29.good" => {"freebusy", 200}})
    assert ask(credential) == {:ok, Google.json("freebusy")}
  end

  test "is an error on a 500", %{bypass: bypass, credential: credential} do
    free_busy(bypass, %{"ya29.good" => {"error-500", 500}})

    assert ask(credential) ==
             {:error, %Error{message: "Google answered 500", reason: {:status, 500}}}
  end

  test "is an error when Google times out (calendar:V3)", %{
    bypass: bypass,
    credential: credential
  } do
    Google.impatient(bypass)
    Bypass.stub(bypass, "POST", @path, Google.hold(self(), "freebusy"))
    assert {:error, %Error{reason: :timeout}} = ask(credential)
    Google.release()
    Bypass.pass(bypass)
  end

  describe "an expired access token (calendar:V2, .:V10)" do
    test "refreshes once and retries with the new token", %{
      bypass: bypass,
      credential: credential
    } do
      free_busy(bypass, %{
        "ya29.good" => {"error-401", 401},
        "ya29.fake-access-token" => {"freebusy", 200}
      })

      refresh(bypass)
      assert ask(credential) == {:ok, Google.json("freebusy")}
    end

    test "keeps the refreshed token", %{bypass: bypass, credential: credential} do
      free_busy(bypass, %{
        "ya29.good" => {"error-401", 401},
        "ya29.fake-access-token" => {"freebusy", 200}
      })

      refresh(bypass)
      ask(credential)
      assert Credential.current().access_token == "ya29.fake-access-token"
    end

    test "is an error on a second 401, after exactly one refresh", %{
      bypass: bypass,
      credential: credential
    } do
      free_busy(bypass, %{
        "ya29.good" => {"error-401", 401},
        "ya29.fake-access-token" => {"error-401", 401}
      })

      refresh(bypass)

      assert ask(credential) ==
               {:error, %Error{message: "Google answered 401", reason: {:status, 401}}}

      assert_received :refreshed
      refute_received :refreshed
    end

    test "is an error when the refresh is refused", %{bypass: bypass, credential: credential} do
      free_busy(bypass, %{"ya29.good" => {"error-401", 401}})
      refresh(bypass, &Plug.Conn.resp(&1, 400, ~s({"error":"invalid_grant"})))

      assert ask(credential) ==
               {:error, %Error{message: "Google answered 400", reason: {:status, 400}}}
    end

    test "is an error when the refresh carries no access token", %{
      bypass: bypass,
      credential: credential
    } do
      free_busy(bypass, %{"ya29.good" => {"error-401", 401}})
      refresh(bypass, &Plug.Conn.resp(&1, 200, ~s({"expires_in":3599})))
      assert ask(credential) == {:error, %Error{message: "Google answered no access token"}}
    end

    test "is an error when the calendar was disconnected meanwhile", %{
      bypass: bypass,
      credential: credential
    } do
      free_busy(bypass, %{"ya29.good" => {"error-401", 401}})
      refresh(bypass)
      Credential.delete_all()
      assert ask(credential) == {:error, %Error{message: "Google calendar disconnected"}}
    end

    test "gives the retry its own timeout", %{bypass: bypass, credential: credential} do
      Google.impatient(bypass)
      held = Google.hold(self(), "freebusy")

      Bypass.expect(bypass, "POST", @path, fn conn ->
        case Google.bearer(conn) do
          "ya29.good" -> Google.reply(conn, "error-401", 401)
          _refreshed -> held.(conn)
        end
      end)

      refresh(bypass)
      assert {:error, %Error{message: "Google unreachable", reason: :timeout}} = ask(credential)
      assert_received :refreshed
      Google.release()
      Bypass.pass(bypass)
    end
  end
end
