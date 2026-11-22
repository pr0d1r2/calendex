defmodule Calendex.Booking.Web.RescheduleControllerTest do
  use CalendexWeb.ConnCase, async: true
  use Oban.Testing, repo: Calendex.Repo

  import Calendex.Booking.Factory

  alias Calendex.Booking.Bookings
  alias Calendex.Booking.NoticeJob
  alias Calendex.Booking.Record
  alias Calendex.Calendar.Google
  alias Calendex.Repo

  setup do
    offering = seed()
    %{offering: offering, booking: book(offering, first(), token: "t0k")}
  end

  defp move(conn, start), do: post(conn, "/b/t0k/reschedule", %{"start_at" => start})

  defp later, do: DateTime.add(first(), 1, :hour)

  describe "GET /b/:token/reschedule" do
    test "is the slot page, its own slot counted free, in the booking's zone", %{conn: conn} do
      html = html_response(get(conn, "/b/t0k/reschedule?week=#{Date.to_iso8601(week())}"), 200)
      assert html =~ ~s(id="reschedule-form")
      assert html =~ ~s(id="slot-#{DateTime.to_unix(first())}")
      assert html =~ "Times in Europe/Warsaw"
    end

    test "takes the tz param", %{conn: conn} do
      assert html_response(get(conn, "/b/t0k/reschedule?tz=UTC"), 200) =~ "Times in UTC"
    end

    test "answers 303 /b/:token for a cancelled booking", %{conn: conn, booking: booking} do
      Bookings.cancel(booking, DateTime.utc_now())
      assert redirected_to(get(conn, "/b/t0k/reschedule"), 303) == "/b/t0k"
    end

    test "is 404 once the event type is gone", %{conn: conn, booking: booking} do
      Repo.update_all(Record, set: [event_type_id: booking.event_type_id + 1000])
      assert html_response(get(conn, "/b/t0k/reschedule"), 404) =~ ~s(id="problem")
    end
  end

  describe "POST /b/:token/reschedule" do
    test "moves it: 303 /b/:token, SEQUENCE + 1, the notice queued (.:V7)", %{
      conn: conn,
      booking: booking
    } do
      assert redirected_to(move(conn, DateTime.to_iso8601(later())), 303) == "/b/t0k"
      assert %{sequence: 1} = Repo.get!(Record, booking.id)
      assert_enqueued(worker: NoticeJob, args: %{"kind" => "reschedule"})
    end

    test "is 409 for a taken slot", %{conn: conn, offering: offering} do
      book(offering, later())
      assert html_response(move(conn, DateTime.to_iso8601(later())), 409) =~ "no longer free"
    end

    test "is 422 for a start that is not ISO 8601", %{conn: conn} do
      assert html_response(move(conn, "tomorrow"), 422) =~ "not a valid time"
    end

    test "is 503 when the fake Google fails (.:V5)", %{conn: conn} do
      Calendex.Calendar.Factory.insert(:calendar_credential)
      bypass = Google.open()
      Bypass.stub(bypass, "POST", "/calendar/v3/freeBusy", &Google.reply(&1, "error-500", 500))
      assert html_response(move(conn, DateTime.to_iso8601(later())), 503) =~ ~s(id="problem")
    end

    test "answers 303 /b/:token for a cancelled booking, moving nothing", %{
      conn: conn,
      booking: booking
    } do
      Bookings.cancel(booking, DateTime.utc_now())
      assert redirected_to(move(conn, DateTime.to_iso8601(later())), 303) == "/b/t0k"
      assert %{sequence: 0} = Repo.get!(Record, booking.id)
    end
  end
end
