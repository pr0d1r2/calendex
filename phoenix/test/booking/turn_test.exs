defmodule Calendex.Booking.TurnTest do
  # One notice job of a booking at a time, in the order queued, and the
  # steps a job finished kept across its retries (.:V6).
  use Calendex.DataCase, async: true

  import Calendex.Booking.Factory

  alias Calendex.Booking.NoticeJob
  alias Calendex.Booking.Turn

  setup do
    offering = seed()
    %{booking: book(offering, first()), other: book(offering, DateTime.add(first(), 2, :hour))}
  end

  defp queue(booking, kind) do
    {:ok, job} =
      booking.id
      |> NoticeJob.job(kind, "t")
      |> Oban.insert()

    Repo.get!(Oban.Job, job.id)
  end

  defp finish(job, state) do
    query = from(j in Oban.Job, where: j.id == ^job.id)
    Repo.update_all(query, set: [state: state])
  end

  describe "ahead?/1" do
    test "is true while an earlier job of the same booking is unfinished", %{booking: booking} do
      first = queue(booking, "confirmation")
      second = queue(booking, "cancel")
      refute Turn.ahead?(first)
      assert Turn.ahead?(second)

      for state <- ~w(scheduled executing retryable) do
        finish(first, state)
        assert Turn.ahead?(second)
      end
    end

    test "is false once the earlier job completed, was discarded or cancelled", %{
      booking: booking
    } do
      first = queue(booking, "confirmation")
      second = queue(booking, "cancel")

      for state <- ~w(completed discarded cancelled) do
        finish(first, state)
        refute Turn.ahead?(second)
      end
    end

    test "ignores another booking's jobs", %{booking: booking, other: other} do
      queue(other, "confirmation")
      cancel = queue(booking, "cancel")
      refute Turn.ahead?(cancel)
    end

    test "is false for a job never queued (a test's built job)", %{booking: booking} do
      refute Turn.ahead?(%Oban.Job{id: nil, args: %{"id" => booking.id}})
    end
  end

  describe "done/3 and done?/2" do
    test "keep a step on the stored job, for its next attempt", %{booking: booking} do
      job = queue(booking, "reschedule")
      refute Turn.done?(job, "synced")
      assert Turn.done(job, "synced", true) == :ok
      stored = Repo.get!(Oban.Job, job.id)
      assert Turn.done?(stored, "synced")
      assert Turn.done(stored, "event", %{"id" => "e"}) == :ok
      assert Repo.get!(Oban.Job, job.id).meta == %{"synced" => true, "event" => %{"id" => "e"}}
    end

    test "keep nothing for a job never queued" do
      assert Turn.done(%Oban.Job{id: nil, meta: %{}}, "synced", true) == :ok
    end
  end

  test "step/2 reads what an earlier attempt kept" do
    assert Turn.step(%Oban.Job{meta: %{"event" => %{"id" => "e"}}}, "event") == %{"id" => "e"}
    assert Turn.step(%Oban.Job{meta: %{}}, "event") == nil
  end
end
