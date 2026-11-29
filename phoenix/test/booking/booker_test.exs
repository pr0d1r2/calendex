defmodule Calendex.Booking.BookerTest do
  use Calendex.DataCase, async: true
  use Oban.Testing, repo: Calendex.Repo

  import Calendex.Booking.Factory

  alias Calendex.Booking.Booker
  alias Calendex.Booking.Bookings
  alias Calendex.Booking.NoticeJob
  alias Calendex.Booking.Record
  alias Calendex.Booking.Request
  alias Calendex.Booking.Token
  alias Calendex.Calendar.Google

  setup do
    %{offering: seed(), now: DateTime.utc_now()}
  end

  defp request(changes \\ %{}) do
    %{
      "start_at" => DateTime.to_iso8601(first()),
      "tz" => "Europe/Warsaw",
      "name" => "Ada",
      "email" => "ada@example.com"
    }
    |> Map.merge(changes)
    |> Request.new()
  end

  defp iso(start, minutes) do
    start
    |> DateTime.add(minutes, :minute)
    |> DateTime.to_iso8601()
  end

  defp attach(event) do
    :telemetry_test.attach_event_handlers(self(), [[:calendex, :booking, event]])
  end

  describe "place/3" do
    test "books, queues the confirmation with the token sealed, announces (.:V6)", %{
      offering: offering,
      now: now
    } do
      ref = attach(:booked)
      assert {:ok, token} = Booker.place(offering, request(), now)
      booking = Repo.one!(Record)
      assert booking.token_sha256 == Token.digest(token)
      assert_enqueued(worker: NoticeJob, args: %{"id" => booking.id, "kind" => "confirmation"})
      [job] = all_enqueued(worker: NoticeJob)
      assert Token.unseal(job.args["sealed"]) == token
      id = booking.id
      assert_received {[:calendex, :booking, :booked], ^ref, %{}, %{id: ^id}}
    end

    test "is invalid with the reasons, booking nothing", %{offering: offering, now: now} do
      assert Booker.place(offering, request(%{"email" => "nope"}), now) ==
               {:invalid, ["Email is invalid"]}

      refute Repo.exists?(Record)
    end

    test "is taken for a slot not free now (booking:V2)", %{offering: offering, now: now} do
      book(offering, first())
      assert Booker.place(offering, request(), now) == {:error, :taken}
    end

    test "is taken off the grid", %{offering: offering, now: now} do
      start = iso(first(), 10)
      assert Booker.place(offering, request(%{"start_at" => start}), now) == {:error, :taken}
    end

    test "is :google and stores nothing when the fake Google fails (.:V5)", %{
      offering: offering,
      now: now
    } do
      Calendex.Calendar.Factory.insert(:calendar_credential)
      bypass = Google.open()
      Bypass.stub(bypass, "POST", "/calendar/v3/freeBusy", &Google.reply(&1, "error-500", 500))
      assert Booker.place(offering, request(), now) == {:error, :google}
      refute Repo.exists?(Record)
    end
  end

  describe "reschedule/5" do
    setup %{offering: offering} do
      %{booking: book(offering, first())}
    end

    test "moves it, queues the notice, announces (.:V7)", %{
      offering: offering,
      booking: booking,
      now: now
    } do
      ref = attach(:rescheduled)
      later = DateTime.add(first(), 1, :hour)
      assert Booker.reschedule(booking, offering, DateTime.to_iso8601(later), "t", now) == :ok
      assert %{start_at: ^later, sequence: 1} = Repo.get!(Record, booking.id)
      assert_enqueued(worker: NoticeJob, args: %{"id" => booking.id, "kind" => "reschedule"})
      assert_received {[:calendex, :booking, :rescheduled], ^ref, %{}, _meta}
    end

    test "counts its own slot free", %{offering: offering, booking: booking, now: now} do
      later = iso(first(), 15)
      start = DateTime.to_iso8601(first())
      assert Booker.reschedule(booking, offering, later, "t", now) == {:error, :taken}
      assert Booker.reschedule(booking, offering, start, "t", now) == :ok
    end

    test "refuses a start that is not ISO 8601", %{offering: offering, booking: booking, now: now} do
      assert Booker.reschedule(booking, offering, "soon", "t", now) == {:error, :start_at}
    end

    test "moves nothing once cancelled after it was read (.:V9, booking:V6)", %{
      offering: offering,
      booking: booking,
      now: now
    } do
      ref = attach(:rescheduled)
      assert Bookings.cancel(booking, now)
      later = DateTime.add(first(), 1, :hour)

      assert Booker.reschedule(booking, offering, DateTime.to_iso8601(later), "t", now) ==
               {:error, :cancelled}

      assert %{start_at: start, sequence: 0} = Repo.get!(Record, booking.id)
      assert start == booking.start_at
      refute_enqueued(worker: NoticeJob, args: %{"kind" => "reschedule"})
      refute_received {[:calendex, :booking, :rescheduled], ^ref, %{}, _meta}
    end
  end

  # Root B8, booking B3: the insert's and the move's transaction first
  # take the advisory lock of every UTC date their padded ranges touch.
  describe "day locks (root B8)" do
    defp capture(fun) do
      test = self()
      id = {__MODULE__, make_ref()}

      :telemetry.attach(
        id,
        [:calendex, :repo, :query],
        fn _event, _measure, meta, _config ->
          if self() == test, do: send(test, {:sql, meta.query, meta.params})
        end,
        nil
      )

      fun.()
      :telemetry.detach(id)
      drain([])
    end

    defp drain(sent) do
      receive do
        {:sql, sql, params} -> drain([{sql, params} | sent])
      after
        0 -> Enum.reverse(sent)
      end
    end

    # The statements after the transaction's begin, as `{sql, params}`.
    defp in_transaction(sent) do
      sent
      |> Enum.drop_while(fn {sql, _params} -> not String.starts_with?(sql, "begin") end)
      |> Enum.drop(1)
    end

    defp locked(sent) do
      sent
      |> Enum.take_while(fn {sql, _params} -> sql == Bookings.lock_sql() end)
      |> Enum.map(fn {_sql, [day]} -> day end)
    end

    test "a booking locks its date first, then inserts", %{offering: offering, now: now} do
      sent =
        in_transaction(capture(fn -> {:ok, _token} = Booker.place(offering, request(), now) end))

      assert locked(sent) == [Date.to_iso8601(first())]
      assert {"INSERT INTO \"bookings\"" <> _rest, _params} = Enum.at(sent, 1)
    end

    test "a move locks the old and the new dates, ascending, then updates", %{
      offering: offering,
      now: now
    } do
      # 70 days ahead: no other test process's day (the factory's are 2 to 6 weeks).
      away = DateTime.add(first(), 70, :day)
      booking = book(offering, away)
      start = DateTime.to_iso8601(first())

      sent =
        in_transaction(
          capture(fn -> :ok = Booker.reschedule(booking, offering, start, "t", now) end)
        )

      days = [first(), away]
      assert locked(sent) == Enum.map(days, &Date.to_iso8601(DateTime.to_date(&1)))
      assert {"SELECT " <> _rest, _params} = Enum.at(sent, 2)
      assert {"UPDATE \"bookings\"" <> _rest, _params} = Enum.at(sent, 3)
    end

    test "the booking and its notice job commit in one transaction (.:V6)", %{
      offering: offering,
      now: now
    } do
      sent = capture(fn -> {:ok, _token} = Booker.place(offering, request(), now) end)

      statements =
        sent
        |> in_transaction()
        |> Enum.map(fn {sql, _params} -> sql end)
        |> Enum.take_while(&(&1 != "commit"))

      assert Enum.any?(statements, &String.starts_with?(&1, "INSERT INTO \"bookings\""))

      assert Enum.any?(
               statements,
               &String.starts_with?(&1, "INSERT INTO \"public\".\"oban_jobs\"")
             )
    end
  end

  describe "cancel/3" do
    test "cancels once, queues the notice, announces; a second does nothing", %{
      offering: offering,
      now: now
    } do
      booking = book(offering, first())
      ref = attach(:cancelled)
      assert Booker.cancel(booking, "t", now)
      refute Booker.cancel(booking, "t", now)
      assert [%{args: %{"kind" => "cancel"}}] = all_enqueued(worker: NoticeJob)
      assert_received {[:calendex, :booking, :cancelled], ^ref, %{}, _meta}
      refute_received {[:calendex, :booking, :cancelled], ^ref, %{}, _meta}
    end
  end
end

defmodule Calendex.Booking.BookerRaceTest do
  # .:V2 for real: 50 concurrent bookings of one slot, each in its own
  # process and database connection, committing, against PostgreSQL's
  # exclusion constraint. Nothing rolls back, so the module runs alone
  # (not async) and empties what it committed.
  use ExUnit.Case, async: false

  import Calendex.Booking.Factory

  alias Calendex.Booking.Booker
  alias Calendex.Booking.Request
  alias Calendex.Repo
  alias Ecto.Adapters.SQL.Sandbox

  @tables "bookings, event_types, availability_rules, oban_jobs"

  setup do
    Sandbox.unboxed_run(Repo, &empty/0)
    on_exit(fn -> Sandbox.unboxed_run(Repo, &empty/0) end)
  end

  defp empty, do: Repo.query!("TRUNCATE #{@tables}")

  test "exactly one booking wins, 49 are taken, none fails" do
    offering = Sandbox.unboxed_run(Repo, fn -> seed() end)
    start = DateTime.to_iso8601(first())
    now = DateTime.utc_now()

    results =
      1..50
      |> Enum.map(fn number ->
        params = %{
          "start_at" => start,
          "tz" => "Europe/Warsaw",
          "name" => "Racer #{number}",
          "email" => "racer-#{number}@example.com"
        }

        Task.async(fn ->
          Sandbox.unboxed_run(Repo, fn -> Booker.place(offering, Request.new(params), now) end)
        end)
      end)
      |> Task.await_many(30_000)

    assert Enum.frequencies_by(results, &elem(&1, 0)) == %{ok: 1, error: 49}
    assert Enum.count(results, &(&1 == {:error, :taken})) == 49
    assert Sandbox.unboxed_run(Repo, fn -> Repo.aggregate("bookings", :count) end) == 1
  end
end
