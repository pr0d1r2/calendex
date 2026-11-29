defmodule Calendex.Booking.Booker do
  @moduledoc """
  What the booker's POSTs do (root §I): book, reschedule, cancel. Each
  checks the slot is free right now, Google asked (booking:V2, .:V5),
  then commits the row and its `NoticeJob` in one transaction, so the
  booking commits first and the calendar call and mail follow it (.:V6);
  the exclusion constraint settles a race between two such checks
  (booking:V1, .:V2). Each change is announced inside that transaction
  (`Calendex.Booking.Events`), so what a follower queues, reminder's job,
  commits with it (.:V8). `now` is the caller's.
  """

  alias Calendex.Booking.Bookings
  alias Calendex.Booking.Commit
  alias Calendex.Booking.Events
  alias Calendex.Booking.NoticeJob
  alias Calendex.Booking.Openings
  alias Calendex.Booking.Record
  alias Calendex.Booking.Request

  @typedoc "Why a booking or a move did not happen."
  @type refusal :: :taken | :google | :cancelled

  @doc """
  Books the offering for the request: `{:ok, raw token}`, `{:invalid,
  reasons}` (422), `{:error, :taken}` (409) or `{:error, :google}` (503,
  nothing stored).
  """
  @spec place(Openings.offering(), Request.t(), DateTime.t()) ::
          {:ok, String.t()} | {:invalid, [String.t()]} | {:error, refusal()}
  def place(offering, %Request{} = request, now) do
    with {:ok, %{start_at: start_at, fields: fields}} <- check(request, offering),
         :ok <- free(%Openings{offering: offering, zone: fields.tz, now: now}, start_at) do
      book(offering, start_at, fields)
    end
  end

  @doc """
  Moves the booking to `start_at` (ISO 8601), its own slot counted free:
  `:ok`, `{:error, :start_at}` (422), `{:error, :taken}` (409),
  `{:error, :google}` (503) or `{:error, :cancelled}` when it was
  cancelled after it was read: nothing moves, no notice (303 `/b/:token`,
  .:V9, booking:V6). Same length and buffers, SEQUENCE + 1 (.:V7).
  """
  @spec reschedule(Record.t(), Openings.offering(), term(), String.t(), DateTime.t()) ::
          :ok | {:error, refusal() | :start_at}
  def reschedule(%Record{} = booking, offering, start_param, token, now) do
    openings = %Openings{offering: offering, zone: booking.tz, now: now, except: booking.id}

    with {:ok, start_at} <- start_time(start_param),
         :ok <- free(openings, start_at),
         {:ok, _moved} <- move(booking, start_at, token) do
      :ok
    end
  end

  @doc """
  Cancels the booking: true for the call that did, which queues the
  calendar delete and the cancel mail; false when it was cancelled
  already, which sends nothing (booking README).
  """
  @spec cancel(Record.t(), String.t(), DateTime.t()) :: boolean()
  def cancel(%Record{} = booking, token, now) do
    result =
      Commit.run(fn ->
        with true <- Bookings.cancel(booking, now),
             {:ok, job} <- Oban.insert(NoticeJob.job(booking.id, "cancel", token)),
             :ok <- Events.announce(:cancelled, booking.id) do
          {:ok, job}
        else
          false -> {:error, :cancelled}
        end
      end)

    match?({:ok, _job}, result)
  end

  # The row as locked: SEQUENCE + 1 comes from it, not from the read (.:V7).
  defp active(booking) do
    case Bookings.lock_active(booking) do
      nil -> {:error, :cancelled}
      locked -> {:ok, locked}
    end
  end

  defp check(request, offering) do
    case Request.check(request, offering.questions) do
      {:ok, booking} -> {:ok, booking}
      {:error, reasons} -> {:invalid, reasons}
    end
  end

  defp start_time(param) do
    case Request.start_time(param) do
      nil -> {:error, :start_at}
      start_at -> {:ok, start_at}
    end
  end

  defp free(openings, start_at) do
    case Openings.free?(openings, start_at) do
      {:ok, true} -> :ok
      {:ok, false} -> {:error, :taken}
      {:error, _error} -> {:error, :google}
    end
  end

  defp book(offering, start_at, fields) do
    padded =
      offering
      |> Record.times(start_at)
      |> then(&struct(Record, &1))
      |> Bookings.padded()

    Commit.run(fn ->
      Bookings.lock_days([padded])

      with {:ok, booking, token} <- Record.book(offering, start_at, fields),
           {:ok, _job} <- Oban.insert(NoticeJob.job(booking.id, "confirmation", token)),
           :ok <- Events.announce(:booked, booking.id) do
        {:ok, token}
      end
    end)
  end

  defp move(booking, start_at, token) do
    length = DateTime.diff(booking.end_at, booking.start_at, :second)
    moved = %{booking | start_at: start_at, end_at: DateTime.add(start_at, length, :second)}
    ranges = [Bookings.padded(booking), Bookings.padded(moved)]

    Commit.run(fn ->
      Bookings.lock_days(ranges)

      with {:ok, locked} <- active(booking),
           {:ok, moved} <- Record.move(locked, start_at),
           {:ok, _job} <- Oban.insert(NoticeJob.job(moved.id, "reschedule", token)),
           :ok <- Events.announce(:rescheduled, moved.id) do
        {:ok, moved}
      end
    end)
  end
end
