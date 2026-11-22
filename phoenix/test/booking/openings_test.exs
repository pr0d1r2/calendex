defmodule Calendex.Booking.OpeningsTest do
  use Calendex.DataCase, async: true

  import Calendex.Booking.Factory

  alias Calendex.Booking.Openings
  alias Calendex.Calendar.Error
  alias Calendex.Calendar.Google

  setup do
    offering = seed()
    day = week()
    openings = %Openings{offering: offering, zone: "Europe/Warsaw", now: DateTime.utc_now()}
    %{offering: offering, openings: openings, day: Date.range(day, day, 1)}
  end

  test "starts on the owner's hours, Google not connected (.:V3)", %{
    openings: openings,
    day: day
  } do
    {:ok, starts} = Openings.starts(openings, day)
    assert length(starts) == 16
    assert hd(starts) == first()
  end

  test "keeps active bookings' padded ranges free (.:V2, .:V3)", %{
    offering: offering,
    openings: openings,
    day: day
  } do
    book(offering, first())
    {:ok, starts} = Openings.starts(openings, day)
    refute first() in starts
    assert length(starts) == 15
  end

  test "a reschedule counts its own booking free", %{
    offering: offering,
    openings: openings,
    day: day
  } do
    booking = book(offering, first())
    {:ok, starts} = Openings.starts(%{openings | except: booking.id}, day)
    assert first() in starts
  end

  test "free?/2 asks whether that start is a slot now (booking:V2)", %{openings: openings} do
    assert Openings.free?(openings, first()) == {:ok, true}
    assert Openings.free?(openings, DateTime.add(first(), 10, :minute)) == {:ok, false}
  end

  describe "with a connected calendar (.:V5)" do
    setup do
      insert_credential()
      %{bypass: Google.open()}
    end

    test "leaves Google's busy out", %{bypass: bypass, openings: openings, day: day} do
      busy = %{
        "calendars" => %{
          "primary" => %{
            "busy" => [
              %{
                "start" => DateTime.to_iso8601(first()),
                "end" => DateTime.to_iso8601(an_hour_on())
              }
            ]
          }
        }
      }

      Bypass.expect_once(bypass, "POST", "/calendar/v3/freeBusy", fn conn ->
        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.resp(200, Jason.encode!(busy))
      end)

      {:ok, starts} = Openings.starts(openings, day)
      assert length(starts) == 14
    end

    test "answers Google's failure; without Google it still computes", %{
      bypass: bypass,
      openings: openings,
      day: day
    } do
      Bypass.stub(bypass, "POST", "/calendar/v3/freeBusy", &Google.reply(&1, "error-500", 500))
      assert {:error, %Error{}} = Openings.starts(openings, day)
      assert {:error, %Error{}} = Openings.free?(openings, first())
      assert length(Openings.starts_without_google(openings, day)) == 16
    end
  end

  defp an_hour_on, do: DateTime.add(first(), 1, :hour)

  defp insert_credential, do: Calendex.Calendar.Factory.insert(:calendar_credential)
end
