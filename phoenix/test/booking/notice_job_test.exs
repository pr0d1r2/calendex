defmodule Calendex.Booking.NoticeJobTest do
  use Calendex.DataCase, async: true
  use Oban.Testing, repo: Calendex.Repo

  import Calendex.Booking.Factory

  alias Calendex.Booking.Bookings
  alias Calendex.Booking.NoticeJob
  alias Calendex.Booking.Record
  alias Calendex.Booking.Token
  alias Calendex.Calendar.Google

  @events "/calendar/v3/calendars/primary/events"

  setup do
    %{booking: book(seed(), first())}
  end

  defp run(booking, kind, attempt \\ 1) do
    args = %{"id" => booking.id, "kind" => kind, "sealed" => Token.seal("raw-token")}
    perform_job(NoticeJob, args, attempt: attempt)
  end

  # The text bodies of every mail sent so far, in order.
  defp bodies(acc \\ []) do
    receive do
      {:email, %Swoosh.Email{text_body: body}} -> bodies([body | acc])
    after
      0 -> Enum.reverse(acc)
    end
  end

  defp connect do
    Calendex.Calendar.Factory.insert(:calendar_credential)
    Google.open()
  end

  test "runs on its own queue (phoenix C4), 5 attempts (.:V6)", %{booking: booking} do
    changes = NoticeJob.job(booking.id, "confirmation", "t").changes
    assert {changes.queue, changes.max_attempts} == {"booking_notice", 5}
  end

  test "seals the token in its args (.:V9)", %{booking: booking} do
    %{args: args} = NoticeJob.job(booking.id, "cancel", "raw-token").changes
    assert %{"id" => _id, "kind" => "cancel", "sealed" => sealed} = args
    assert Token.unseal(sealed) == "raw-token"
  end

  test "refuses an unknown kind", %{booking: booking} do
    assert_raise RuntimeError, fn -> run(booking, "reminder") end
  end

  test "waits 2^n seconds after attempt n" do
    assert Enum.map(1..4, &NoticeJob.backoff(%Oban.Job{attempt: &1})) == [2, 4, 8, 16]
  end

  describe "without a connected calendar" do
    test "confirms to booker then owner; the owner told there is no Meet link", %{
      booking: booking
    } do
      assert run(booking, "confirmation") == :ok
      assert [booker, owner] = bodies()
      assert booker =~ CalendexWeb.Endpoint.url() <> "/b/raw-token"
      refute owner =~ "/b/raw-token"
      assert owner =~ "No Google Meet link"
    end
  end

  test "mails nothing for a booking cancelled before it ran", %{booking: booking} do
    Bookings.cancel(booking, DateTime.utc_now())
    assert run(booking, "confirmation") == :ok
    assert bodies() == []
  end

  describe "with a connected calendar" do
    setup do
      %{bypass: connect()}
    end

    test "inserts the event before confirming, keeping its id and Meet link (.:V6)", %{
      booking: booking,
      bypass: bypass
    } do
      Bypass.expect_once(bypass, "POST", @events, &Google.reply(&1, "event"))
      assert run(booking, "confirmation") == :ok

      assert %{google_event_id: "fakeevent0000000000000000", meet_url: meet} =
               Repo.get!(Record, booking.id)

      assert hd(bodies()) =~ meet
    end

    # booking B4: a mail failure after the insert makes Oban run the whole
    # job again; the retry must not insert a second event.
    test "a retried confirmation inserts nothing again, mailing the kept Meet link", %{
      booking: booking
    } do
      booking
      |> Ecto.Changeset.change(
        google_event_id: "fakeevent0000000000000000",
        meet_url: "https://meet.example/kept"
      )
      |> Repo.update!()

      assert run(booking, "confirmation", 2) == :ok
      assert hd(bodies()) =~ "https://meet.example/kept"
    end

    test "retries an insert failure, mailing nothing yet", %{booking: booking, bypass: bypass} do
      Bypass.expect_once(bypass, "POST", @events, &Google.reply(&1, "error-500", 500))
      assert {:error, %Calendex.Calendar.Error{}} = run(booking, "confirmation")
      assert bodies() == []
    end

    test "after the fifth failure confirms anyway, without a Meet link (.:V6)", %{
      booking: booking,
      bypass: bypass
    } do
      Bypass.expect_once(bypass, "POST", @events, &Google.reply(&1, "error-500", 500))
      assert run(booking, "confirmation", 5) == :ok
      assert [_booker, owner] = bodies()
      assert owner =~ "No Google Meet link"
    end

    test "moves the inserted event on reschedule (.:V7)", %{booking: booking, bypass: bypass} do
      Record.put_event(booking, "ev1", nil)
      Bypass.expect_once(bypass, "PATCH", @events <> "/ev1", &Google.reply(&1, "event"))
      assert run(booking, "reschedule") == :ok
      assert length(bodies()) == 2
    end

    test "retries a failed move", %{booking: booking, bypass: bypass} do
      Record.put_event(booking, "ev1", nil)
      Bypass.expect_once(bypass, "PATCH", @events <> "/ev1", &Google.reply(&1, "error-500", 500))
      assert {:error, _error} = run(booking, "reschedule")
    end

    test "deletes the inserted event on cancel (.:V7)", %{booking: booking, bypass: bypass} do
      Record.put_event(booking, "ev1", nil)
      Bypass.expect_once(bypass, "DELETE", @events <> "/ev1", &Plug.Conn.resp(&1, 204, ""))
      assert run(booking, "cancel") == :ok
      assert length(bodies()) == 2
    end

    test "asks Google nothing on reschedule or cancel when no event was inserted", %{
      booking: booking
    } do
      assert run(booking, "reschedule") == :ok
      assert run(booking, "cancel") == :ok
      assert length(bodies()) == 4
    end
  end
end
