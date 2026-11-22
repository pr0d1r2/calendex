defmodule Calendex.CalendarTest do
  use Calendex.DataCase, async: true

  import Calendex.Calendar.Factory

  alias Calendex.Calendar
  alias Calendex.Calendar.Error
  alias Calendex.Calendar.Google
  alias Calendex.HubGraph

  @from ~U[2026-01-05 00:00:00Z]
  @to ~U[2026-01-12 00:00:00Z]
  @events "/calendar/v3/calendars/primary/events"

  test "boundary deps are the hub graph's (phoenix/lib V1)" do
    assert HubGraph.boundary_deps(Calendex.Calendar) == HubGraph.hub_deps("calendar")
  end

  test "start_client/0 starts the client's own httpc profile, again harmlessly (calendar:V4)" do
    assert Calendar.start_client() == :ok

    assert {:ok, [max_keep_alive_length: 0]} =
             :httpc.get_options([:max_keep_alive_length], :calendex_calendar)
  end

  test "names its tables calendar_*" do
    assert Calendar.Credential.__schema__(:source) == "calendar_credentials"
  end

  test "without a connected calendar, is not connected and asks Google nothing" do
    Google.open()
    refute Calendar.connected?()
    assert Calendar.busy(@from, @to) == {:ok, []}
    assert Calendar.insert_event(Google.invite()) == {:ok, nil}
    assert Calendar.update_event("e", Google.invite()) == {:ok, nil}
    assert Calendar.delete_event("e") == :ok
  end

  describe "with a connected calendar" do
    setup do
      insert(:calendar_credential)
      %{bypass: Google.open()}
    end

    test "is connected" do
      assert Calendar.connected?()
    end

    test "fetches busy from Google on every call, uncached (.:V5)", %{bypass: bypass} do
      test = self()

      Bypass.expect(bypass, "POST", "/calendar/v3/freeBusy", fn conn ->
        send(test, :asked)
        Google.reply(conn, "freebusy")
      end)

      assert {:ok, [_first | _rest]} = Calendar.busy(@from, @to)
      assert {:ok, [_first | _rest]} = Calendar.busy(@from, @to)
      assert_received :asked
      assert_received :asked
    end

    test "inserts an event with its Meet link (.:V6)", %{bypass: bypass} do
      Bypass.expect_once(bypass, "POST", @events, &Google.reply(&1, "event"))
      assert Calendar.insert_event(Google.invite()) == {:ok, Google.event()}
    end

    test "updates an event (.:V7)", %{bypass: bypass} do
      Bypass.expect_once(bypass, "PATCH", @events <> "/e", &Google.reply(&1, "event"))
      assert Calendar.update_event("e", Google.invite()) == {:ok, Google.event()}
    end

    test "deletes an event (.:V7)", %{bypass: bypass} do
      Bypass.expect_once(bypass, "DELETE", @events <> "/e", &Plug.Conn.resp(&1, 204, ""))
      assert Calendar.delete_event("e") == :ok
    end

    test "is an error when Google times out (.:V5)", %{bypass: bypass} do
      Google.impatient(bypass)

      Bypass.stub(bypass, "POST", "/calendar/v3/freeBusy", fn conn ->
        Process.sleep(Google.timeout() * 3)
        Google.reply(conn, "freebusy")
      end)

      assert {:error, %Error{message: "Google unreachable"}} = Calendar.busy(@from, @to)
      Bypass.pass(bypass)
    end
  end
end
