defmodule Calendex.Calendar.ResourceTest do
  use ExUnit.Case, async: true

  alias Calendex.Calendar.Error
  alias Calendex.Calendar.Google
  alias Calendex.Calendar.Resource

  describe "free_busy/2" do
    test "asks the primary calendar for the range, in UTC to the second" do
      assert Resource.free_busy(~U[2026-01-05 00:00:00.123456Z], ~U[2026-01-12 00:00:00Z]) == %{
               timeMin: "2026-01-05T00:00:00Z",
               timeMax: "2026-01-12T00:00:00Z",
               items: [%{id: "primary"}]
             }
    end

    test "turns a zoned time into UTC" do
      warsaw =
        DateTime.shift_zone!(~U[2026-01-05 09:00:00Z], "Europe/Warsaw", Tz.TimeZoneDatabase)

      assert Resource.free_busy(warsaw, warsaw).timeMin == "2026-01-05T09:00:00Z"
    end
  end

  describe "busy/1" do
    test "reads every busy interval of the fixture week as UTC intervals" do
      json = Google.json("freebusy")
      {:ok, busy} = Resource.busy(json)
      assert {length(busy), hd(busy)} == {5, {~U[2026-01-05 10:00:00Z], ~U[2026-01-05 11:00:00Z]}}
    end

    test "reads no busy when Google lists none for the calendar" do
      assert Resource.busy(%{"calendars" => %{}}) == {:ok, []}
    end

    test "is an error for an answer that is not an object" do
      assert Resource.busy([]) == {:error, %Error{message: "Google answered no free/busy"}}
    end

    test "is an error for a busy interval it cannot read" do
      for bad <- [%{"start" => "soon", "end" => "later"}, %{"start" => 1}] do
        json = %{"calendars" => %{"primary" => %{"busy" => [bad]}}}

        assert Resource.busy(json) ==
                 {:error, %Error{message: "Google answered a bad busy interval"}}
      end
    end
  end

  # The JSON a body sends, read back: string keys, as Google reads it.
  defp as_json(body) do
    body
    |> Jason.encode!()
    |> Jason.decode!()
  end

  test "event/1 is the events resource of the invite" do
    assert as_json(Resource.event(Google.invite())) == Google.update_body()
  end

  test "with_meet/1 adds a Meet request keyed by the booking id (.:V6)" do
    assert as_json(Resource.with_meet(Google.invite())) == Google.insert_body()
  end
end
