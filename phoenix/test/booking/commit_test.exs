defmodule Calendex.Booking.CommitTest do
  use Calendex.DataCase, async: true

  alias Calendex.Booking.Commit

  @deadlock %Postgrex.Error{postgres: %{code: :deadlock_detected}}

  # A transaction body that deadlocks `times` times, then answers :ok.
  defp deadlocks(times) do
    counter = :counters.new(1, [])

    fn ->
      :counters.add(counter, 1, 1)

      case :counters.get(counter, 1) > times do
        true -> {:ok, :committed}
        false -> raise @deadlock
      end
    end
  end

  test "commits what the body answers" do
    assert Commit.run(fn -> {:ok, 1} end) == {:ok, 1}
    assert Commit.run(fn -> {:error, :no} end) == {:error, :no}
  end

  test "runs a deadlocked body again (booking B2)" do
    body = deadlocks(2)
    assert Commit.run(body) == {:ok, :committed}
  end

  test "is taken after the last try" do
    body = deadlocks(3)
    assert Commit.run(body) == {:error, :taken}
  end

  test "raises any other database error" do
    assert_raise Postgrex.Error, fn ->
      Commit.run(fn -> Repo.query!("SELECT * FROM no_such_table") end)
    end
  end
end
