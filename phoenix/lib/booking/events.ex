defmodule Calendex.Booking.Events do
  @moduledoc """
  Every change of a booking is announced inside the transaction that
  writes it, before the commit (.:V8): each follower runs there, in the
  writing process, so what it queues (reminder's job) commits with the
  change or not at all. Reminder follows bookings this way without
  booking knowing reminder (booking README).

  `:telemetry` announced after the commit until wave 28: a handler's
  error could only be logged, since `:telemetry` detaches a handler that
  raises, and the reminder was lost (reminder B1). A follower here
  answers `{:error, reason}` instead, and `announce/2` raises, which rolls
  the write back. Followers live in `:persistent_term`, set once at boot.
  """

  @key {__MODULE__, :followers}

  @kinds [:booked, :rescheduled, :cancelled]

  @typedoc "A change of a booking."
  @type kind :: :booked | :rescheduled | :cancelled

  @typedoc "A follower: told each change and booking id; an error rolls the change back."
  @type follower :: (kind(), pos_integer() -> {:error, term()} | term())

  @doc "The changes announced, in Rails' `Booking::EVENTS` order."
  @spec kinds() :: [kind(), ...]
  def kinds, do: @kinds

  @doc "Runs `fun` on every change from now on; again under one name replaces it."
  @spec follow(term(), follower()) :: :ok
  def follow(name, fun) when is_function(fun, 2) do
    update(&Map.put(&1, name, fun))
  end

  @doc "Stops the follower of that name."
  @spec unfollow(term()) :: :ok
  def unfollow(name), do: update(&Map.delete(&1, name))

  # Read, change and write the followers as one step: two callers at once
  # (async tests registering followers) would otherwise drop each other's
  # change (booking B12).
  defp update(change) do
    :global.trans({__MODULE__, self()}, fn ->
      :persistent_term.put(@key, change.(followers()))
    end)
  end

  @doc """
  Announces a change of the booking with that id to every follower, in
  the caller's transaction; raises on a follower's `{:error, reason}`.
  """
  @spec announce(kind(), pos_integer()) :: :ok
  def announce(kind, id) when kind in @kinds do
    Enum.each(followers(), fn {name, fun} ->
      case fun.(kind, id) do
        {:error, reason} ->
          raise "#{inspect(name)} refused #{kind} of booking #{id}: #{inspect(reason)}"

        _done ->
          :ok
      end
    end)
  end

  defp followers, do: :persistent_term.get(@key, %{})
end
