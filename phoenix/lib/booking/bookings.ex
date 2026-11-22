defmodule Calendex.Booking.Bookings do
  @moduledoc """
  The queries over the bookings table (`Calendex.Booking.Record`): by
  token or id, the padded ranges slots keep free (.:V2, .:V3), the
  public and admin lists, and the one-shot cancel.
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

  defp active, do: from(b in Record, where: is_nil(b.cancelled_at))

  defp leave_out(query, nil), do: query
  defp leave_out(query, id), do: where(query, [b], b.id != ^id)
end
