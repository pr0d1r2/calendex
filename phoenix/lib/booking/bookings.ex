defmodule Calendex.Booking.Bookings do
  @moduledoc """
  The queries over the bookings table (`Calendex.Booking.Record`): by
  token or id, the padded ranges slots keep free (.:V2, .:V3), the
  public and admin lists, the one-shot cancel and the move's guard.
  """
  import Ecto.Query

  alias Calendex.Booking.Record
  alias Calendex.Booking.Token
  alias Calendex.Repo

  @typedoc "A UTC interval, end exclusive: what slots must keep free."
  @type interval :: {DateTime.t(), DateTime.t()}

  @doc "The booking of a raw token, or nil."
  @spec with_token(term()) :: Record.t() | nil
  def with_token(token) when is_binary(token),
    do: Repo.get_by(Record, token_sha256: Token.digest(token))

  def with_token(_token), do: nil

  @doc "The booking with that id, or nil."
  @spec find(term()) :: Record.t() | nil
  def find(id) when is_integer(id), do: Repo.get(Record, id)
  def find(_id), do: nil

  # One statement per UTC date, the same SQL in every build (root V2,
  # root B8, booking B3).
  @lock_sql "SELECT pg_advisory_xact_lock(hashtext('calendex:booking:' || $1::text))"

  @doc "The day lock statement, its one parameter the date as `YYYY-MM-DD`."
  @spec lock_sql() :: String.t()
  def lock_sql, do: @lock_sql

  @doc """
  Takes the transaction's advisory lock of every UTC date the padded
  intervals touch, ascending: an insert or a move runs it as its
  transaction's first statements, so overlapping writes queue on a
  shared date instead of waiting on each other in the exclusion check
  until PostgreSQL breaks the cycle (root B8). The locks end with the
  transaction. Answers the dates locked.
  """
  @spec lock_days([interval()]) :: [Date.t()]
  def lock_days(intervals) do
    dates = days(intervals)
    Enum.each(dates, &Repo.query!(@lock_sql, [Date.to_iso8601(&1)]))
    dates
  end

  @doc "The UTC dates the end-exclusive intervals touch, ascending, each once."
  @spec days([interval()]) :: [Date.t()]
  def days(intervals) do
    intervals
    |> Enum.flat_map(&dates_of/1)
    |> Enum.uniq()
    |> Enum.sort(Date)
  end

  defp dates_of({from, to}) do
    last =
      to
      |> DateTime.add(-1, :microsecond)
      |> DateTime.to_date()

    from
    |> DateTime.to_date()
    |> Date.range(last)
    |> Enum.to_list()
  end

  @doc "The range the exclusion constraint guards: buffers included (.:V2)."
  @spec padded(Record.t()) :: interval()
  def padded(%Record{} = booking) do
    {DateTime.add(booking.start_at, -booking.buffer_before, :minute),
     DateTime.add(booking.end_at, booking.buffer_after, :minute)}
  end

  @doc """
  The padded ranges of active bookings that may touch `[from, to)`, but
  the one with id `except`: what the slot computation must keep free
  (.:V3). A day either side covers any buffer.
  """
  @spec near(DateTime.t(), DateTime.t(), integer() | nil) :: [interval()]
  def near(from, to, except) do
    before = DateTime.add(to, 1, :day)
    since = DateTime.add(from, -1, :day)

    active()
    |> where([b], b.start_at < ^before and b.end_at > ^since)
    |> leave_out(except)
    |> Repo.all()
    |> Enum.map(&padded/1)
  end

  @doc "Active bookings starting in `[from, to)`, by start."
  @spec starting(DateTime.t(), DateTime.t()) :: [Record.t()]
  def starting(from, to) do
    active()
    |> where([b], b.start_at >= ^from and b.start_at < ^to)
    |> order_by([b], [b.start_at, b.id])
    |> Repo.all()
  end

  @doc "Bookings, cancelled too, ending at `since` or later, by start, at most `limit`."
  @spec ending_since(DateTime.t(), pos_integer()) :: [Record.t()]
  def ending_since(since, limit) do
    query =
      from(b in Record,
        where: b.end_at >= ^since,
        order_by: [b.start_at, b.id],
        limit: ^limit
      )

    Repo.all(query)
  end

  @doc """
  Cancels it at `now`: true for the one call that did, false for every
  later or concurrent one. One `UPDATE ... WHERE cancelled_at IS NULL`
  holds the row lock, so a concurrent second cancel matches nothing.
  """
  @spec cancel(Record.t(), DateTime.t()) :: boolean()
  def cancel(%Record{id: id}, now) do
    query = from(b in Record, where: b.id == ^id and is_nil(b.cancelled_at))
    {count, _rows} = Repo.update_all(query, set: [cancelled_at: now, updated_at: now])
    count == 1
  end

  @doc """
  Locks the booking's row for this transaction only while it is active
  (`SELECT .. WHERE cancelled_at IS NULL FOR UPDATE`): the row as locked,
  or nil when it was cancelled since it was read, so a move moves nothing
  (.:V9, booking:V6). Go guards its `MoveBooking` UPDATE alike; Ecto's
  update `filters` cannot say `IS NULL` (ecto_sql 3.14 binds the nil).
  A racing cancel or move waits for the move's commit, and the move
  takes SEQUENCE + 1 from the row answered here, never from the one the
  request read (.:V7, booking B7).
  """
  @spec lock_active(Record.t()) :: Record.t() | nil
  def lock_active(%Record{id: id}) do
    query = from(b in active(), where: b.id == ^id, lock: "FOR UPDATE")
    Repo.one(query)
  end

  @doc """
  Keeps the inserted event's id and Meet link only while the booking is
  active, in one `UPDATE .. WHERE cancelled_at IS NULL`: true, or false
  when it was cancelled meanwhile, and the caller deletes the event
  (.:V6). A racing cancel waits for it, or it for the cancel.
  """
  @spec keep_event(Record.t(), String.t(), String.t() | nil) :: boolean()
  def keep_event(%Record{id: id}, event_id, meet_url) do
    query = from(b in active(), where: b.id == ^id)
    now = DateTime.utc_now()
    set = [google_event_id: event_id, meet_url: meet_url, updated_at: now]
    {count, _rows} = Repo.update_all(query, set: set)
    count == 1
  end

  defp active, do: from(b in Record, where: is_nil(b.cancelled_at))

  defp leave_out(query, nil), do: query
  defp leave_out(query, id), do: where(query, [b], b.id != ^id)
end
