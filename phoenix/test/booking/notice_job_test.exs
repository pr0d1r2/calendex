defmodule Calendex.Booking.NoticeJobTest do
  use Calendex.DataCase, async: true
  use Oban.Testing, repo: Calendex.Repo

  import Calendex.Booking.Factory

  alias Calendex.Booking.Bookings
  alias Calendex.Booking.NoticeJob
  alias Calendex.Booking.Record
  alias Calendex.Booking.Token
  alias Calendex.Calendar.Google
  alias Ecto.Adapters.SQL.Sandbox

  @events "/calendar/v3/calendars/primary/events"

  setup do
    %{booking: book(seed(), first())}
  end

  defp run(booking, kind, attempt \\ 1, meta \\ %{}) do
    args = %{"id" => booking.id, "kind" => kind, "sealed" => Token.seal("raw-token")}
    perform_job(NoticeJob, args, attempt: attempt, meta: meta)
  end

  # The job as Oban stores it, so it carries its id, fetched for its first attempt.
  defp queued(booking, kind) do
    {:ok, job} =
      booking.id
      |> NoticeJob.job(kind, "raw-token")
      |> Oban.insert()

    %{Repo.get!(Oban.Job, job.id) | attempt: 1, attempted_at: DateTime.utc_now()}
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

  # A cancel's job ran beside the confirmation's insert still in flight
  # (booking B8): one at a time now, in the order queued (.:V6).
  test "waits while an earlier notice job of its booking is unfinished (.:V6)", %{
    booking: booking
  } do
    confirmation = queued(booking, "confirmation")
    cancel = queued(booking, "cancel")
    assert perform_job(cancel) == {:snooze, 1}
    assert bodies() == []
    assert perform_job(confirmation) == :ok

    finished = from(j in Oban.Job, where: j.id == ^confirmation.id)
    Repo.update_all(finished, set: [state: "completed"])

    assert perform_job(cancel) == :ok
    assert length(bodies()) == 4
  end

  test "a retry repeats no step done: the calendar synced, it only mails (.:V6)", %{
    booking: booking
  } do
    Bookings.keep_event(booking, "ev1", nil)
    assert run(booking, "reschedule", 2, %{"synced" => true}) == :ok
    assert length(bodies()) == 2
  end

  test "a retried move of a booking cancelled since mails nothing: the cancel's mail follows",
       %{booking: booking} do
    Bookings.cancel(booking, DateTime.utc_now())
    assert run(booking, "reschedule", 2, %{"synced" => true}) == :ok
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

    # booking B8: the insert answered after the booker cancelled; its id
    # was kept on a cancelled booking and the event stayed (.:V6).
    test "deletes the event of a booking cancelled while it was inserted, mailing nothing", %{
      booking: booking,
      bypass: bypass
    } do
      test = self()

      Bypass.expect_once(bypass, "POST", @events, fn conn ->
        Sandbox.allow(Repo, test, self())
        assert Bookings.cancel(booking, DateTime.utc_now())
        Google.reply(conn, "event")
      end)

      Bypass.expect_once(
        bypass,
        "DELETE",
        @events <> "/fakeevent0000000000000000",
        &Plug.Conn.resp(&1, 204, "")
      )

      assert run(booking, "confirmation") == :ok
      assert %{google_event_id: nil} = Repo.get!(Record, booking.id)
      assert bodies() == []
    end

    test "keeps the event an earlier attempt inserted, inserting none again (.:V6)", %{
      booking: booking
    } do
      inserted = %{"event" => %{"id" => "ev9", "meet" => "https://meet.example/9"}}
      assert run(booking, "confirmation", 2, inserted) == :ok
      assert %{google_event_id: "ev9"} = Repo.get!(Record, booking.id)
      assert hd(bodies()) =~ "https://meet.example/9"
    end

    test "deletes the event an earlier attempt inserted once the booking is cancelled", %{
      booking: booking,
      bypass: bypass
    } do
      Bookings.cancel(booking, DateTime.utc_now())
      Bypass.expect_once(bypass, "DELETE", @events <> "/ev9", &Plug.Conn.resp(&1, 204, ""))
      assert run(booking, "confirmation", 2, %{"event" => %{"id" => "ev9"}}) == :ok
      assert bodies() == []
    end

    test "retries a failed delete of that event", %{booking: booking, bypass: bypass} do
      Bookings.cancel(booking, DateTime.utc_now())
      Bypass.expect_once(bypass, "DELETE", @events <> "/ev9", &Google.reply(&1, "error-500", 500))
      assert {:error, _error} = run(booking, "confirmation", 2, %{"event" => %{"id" => "ev9"}})
    end

    test "keeps the inserted event on the stored job before anything else", %{
      booking: booking,
      bypass: bypass
    } do
      Bypass.expect_once(bypass, "POST", @events, &Google.reply(&1, "event"))
      job = queued(booking, "confirmation")
      assert perform_job(job) == :ok

      assert %{"synced" => true, "event" => %{"id" => "fakeevent0000000000000000"}} =
               Repo.get!(Oban.Job, job.id).meta
    end

    test "retries a malformed insert reply, then confirms without a Meet link (.:V6)", %{
      booking: booking,
      bypass: bypass
    } do
      Bypass.expect(bypass, "POST", @events, &Plug.Conn.resp(&1, 200, "{}"))
      assert {:error, %Calendex.Calendar.Error{}} = run(booking, "confirmation")
      assert run(booking, "confirmation", 5) == :ok
      assert [_booker, owner] = bodies()
      assert owner =~ "No Google Meet link"
    end

    test "skips the move of a booking cancelled before it ran, mailing nothing (.:V6)", %{
      booking: booking
    } do
      Bookings.keep_event(booking, "ev1", nil)
      Bookings.cancel(booking, DateTime.utc_now())
      assert run(booking, "reschedule") == :ok
      assert bodies() == []
    end

    test "takes a gone event's delete as done, then mails the cancel (.:V6)", %{
      booking: booking,
      bypass: bypass
    } do
      Bookings.keep_event(booking, "ev1", nil)
      Bypass.expect_once(bypass, "DELETE", @events <> "/ev1", &Plug.Conn.resp(&1, 404, ""))
      assert run(booking, "cancel") == :ok
      assert length(bodies()) == 2
    end

    test "moves the inserted event on reschedule (.:V7)", %{booking: booking, bypass: bypass} do
      Bookings.keep_event(booking, "ev1", nil)
      Bypass.expect_once(bypass, "PATCH", @events <> "/ev1", &Google.reply(&1, "event"))
      assert run(booking, "reschedule") == :ok
      assert length(bodies()) == 2
    end

    test "retries a failed move", %{booking: booking, bypass: bypass} do
      Bookings.keep_event(booking, "ev1", nil)
      Bypass.expect_once(bypass, "PATCH", @events <> "/ev1", &Google.reply(&1, "error-500", 500))
      assert {:error, _error} = run(booking, "reschedule")
    end

    test "deletes the inserted event on cancel (.:V7)", %{booking: booking, bypass: bypass} do
      Bookings.keep_event(booking, "ev1", nil)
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
