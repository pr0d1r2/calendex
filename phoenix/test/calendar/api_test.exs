defmodule Calendex.Calendar.ApiTest do
  use Calendex.DataCase, async: true

  import Calendex.Calendar.Factory

  alias Calendex.Calendar.Api
  alias Calendex.Calendar.Error
  alias Calendex.Calendar.Google

  @from ~U[2026-01-05 00:00:00Z]
  @to ~U[2026-01-12 00:00:00Z]
  @events "/calendar/v3/calendars/primary/events"

  describe "without a connected calendar (calendar C1)" do
    setup do
      # Bypass fails the test on any request: nothing may be asked.
      %{bypass: Google.open()}
    end

    test "is not connected" do
      refute Api.connected?()
    end

    test "has no busy intervals" do
      assert Api.busy(@from, @to) == {:ok, []}
    end

    test "inserts, updates and deletes nothing" do
      invite = Google.invite()
      assert Api.insert_event(invite) == {:ok, nil}
      assert Api.update_event("e", invite) == {:ok, nil}
      assert Api.delete_event("e") == :ok
    end
  end

  describe "with a connected calendar" do
    setup do
      insert(:calendar_credential, access_token: "ya29.good")
      %{bypass: Google.open()}
    end

    test "is connected" do
      assert Api.connected?()
    end

    test "asks free/busy of the primary calendar for the range", %{bypass: bypass} do
      Bypass.expect_once(bypass, "POST", "/calendar/v3/freeBusy", fn conn ->
        {json, conn} = Google.json_body(conn)

        assert json == %{
                 "timeMin" => "2026-01-05T00:00:00Z",
                 "timeMax" => "2026-01-12T00:00:00Z",
                 "items" => [%{"id" => "primary"}]
               }

        Google.reply(conn, "freebusy")
      end)

      {:ok, busy} = Api.busy(@from, @to)
      assert List.first(busy) == {~U[2026-01-05 10:00:00Z], ~U[2026-01-05 11:00:00Z]}
      assert length(busy) == 5
    end

    test "is an error when free/busy fails", %{bypass: bypass} do
      Bypass.expect_once(
        bypass,
        "POST",
        "/calendar/v3/freeBusy",
        &Google.reply(&1, "error-500", 500)
      )

      assert Api.busy(@from, @to) ==
               {:error, %Error{message: "Google answered 500", reason: {:status, 500}}}
    end

    test "inserts the event with a Meet request keyed by the booking id (.:V6)", %{bypass: bypass} do
      Bypass.expect_once(bypass, "POST", @events, fn conn ->
        {json, conn} = Google.json_body(conn)
        assert {conn.query_string, json} == {"conferenceDataVersion=1", Google.insert_body()}
        assert Google.bearer(conn) == "ya29.good"
        Google.reply(conn, "event")
      end)

      assert Api.insert_event(Google.invite()) == {:ok, Google.event()}
    end

    test "is an error when Google fails the insert (.:V6)", %{bypass: bypass} do
      Bypass.expect_once(bypass, "POST", @events, &Google.reply(&1, "error-500", 500))
      assert {:error, %Error{}} = Api.insert_event(Google.invite())
    end

    test "patches the event, escaping its id, to the invite (.:V7)", %{bypass: bypass} do
      Bypass.expect_once(bypass, "PATCH", @events <> "/ev%2F1", fn conn ->
        {json, conn} = Google.json_body(conn)
        assert json == Google.update_body()
        Google.reply(conn, "event")
      end)

      assert Api.update_event("ev/1", Google.invite()) == {:ok, Google.event()}
    end

    test "deletes the event (.:V7)", %{bypass: bypass} do
      Bypass.expect_once(bypass, "DELETE", @events <> "/e", &Plug.Conn.resp(&1, 204, ""))
      assert Api.delete_event("e") == :ok
    end

    test "is an error when Google refuses the delete", %{bypass: bypass} do
      Bypass.expect_once(bypass, "DELETE", @events <> "/e", &Google.reply(&1, "error-500", 500))

      assert Api.delete_event("e") ==
               {:error, %Error{message: "Google answered 500", reason: {:status, 500}}}
    end

    # A retried delete, or one of an event the owner removed, finds it
    # gone; done, not an error to retry for 30 s (.:V6).
    for status <- [404, 410] do
      test "takes a #{status} delete as done (.:V6)", %{bypass: bypass} do
        Bypass.expect_once(
          bypass,
          "DELETE",
          @events <> "/e",
          &Plug.Conn.resp(&1, unquote(status), "")
        )

        assert Api.delete_event("e") == :ok
      end
    end

    test "is an error when an insert answers no event id (.:V6)", %{bypass: bypass} do
      Bypass.expect_once(bypass, "POST", @events, &Plug.Conn.resp(&1, 200, ~s({"kind":"x"})))

      assert Api.insert_event(Google.invite()) ==
               {:error, %Error{message: "Google answered no event"}}
    end
  end
end
