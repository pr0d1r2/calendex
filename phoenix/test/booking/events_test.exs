defmodule Calendex.Booking.EventsTest do
  # Announcing runs every follower, reminder's among them, and that one
  # reads the database: the test owns a sandbox connection, so nothing is
  # logged about a process without one.
  use Calendex.DataCase, async: true

  alias Calendex.Booking.Events

  # A follower under a name of this test's own. Followers are global, so
  # it answers `answer` only to this test's process, :ok to any other.
  defp follow(answer) do
    test = self()
    name = {__MODULE__, make_ref()}

    Events.follow(name, fn kind, id ->
      case self() do
        ^test ->
          send(test, {:followed, name, kind, id})
          answer

        _other ->
          :ok
      end
    end)

    on_exit(fn -> Events.unfollow(name) end)
    name
  end

  test "names the changes announced (Rails Booking::EVENTS)" do
    assert Events.kinds() == [:booked, :rescheduled, :cancelled]
  end

  test "runs every follower with the change and the booking id (.:V8)" do
    name = follow(:ok)
    assert Events.announce(:booked, 42) == :ok
    assert_received {:followed, ^name, :booked, 42}
  end

  test "followers added at once all stay (B12)" do
    test = self()
    names = for n <- 1..50, do: {__MODULE__, :at_once, make_ref(), n}

    names
    |> Enum.map(fn name ->
      Task.async(fn ->
        Events.follow(name, fn kind, id ->
          if self() == test, do: send(test, {:followed, name, kind, id})
          :ok
        end)
      end)
    end)
    |> Task.await_many()

    on_exit(fn -> Enum.each(names, &Events.unfollow/1) end)
    assert Events.announce(:booked, 7) == :ok
    for name <- names, do: assert_received({:followed, ^name, :booked, 7})
  end

  test "following again under one name replaces the follower" do
    name = follow(:ok)
    test = self()

    Events.follow(name, fn _kind, _id ->
      if self() == test, do: send(test, :replaced)
      :ok
    end)

    Events.announce(:cancelled, 42)
    assert_received :replaced
    refute_received {:followed, ^name, _kind, _id}
  end

  test "raises on a follower's error, so the write's transaction rolls back (.:V8)" do
    follow({:error, :refused})

    assert_raise RuntimeError, ~r/refused/, fn ->
      Events.announce(:rescheduled, 42)
    end
  end

  test "unfollow/1 stops a follower" do
    name = follow(:ok)
    assert Events.unfollow(name) == :ok
    Events.announce(:booked, 42)
    refute_received {:followed, ^name, _kind, _id}
  end
end
