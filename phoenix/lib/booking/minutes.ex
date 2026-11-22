defmodule Calendex.Booking.Minutes do
  @moduledoc """
  An Ecto type for the `interval` buffer columns (booking README): whole
  minutes in Elixir, a PostgreSQL `interval` in the table, so the
  exclusion constraint pads the range in SQL (.:V2). Postgrex hands an
  interval over as `Postgrex.Interval`; only the seconds and days a
  minute count can make are read back.
  """
  use Ecto.Type

  @impl Ecto.Type
  @spec type() :: :interval
  def type, do: :interval

  @impl Ecto.Type
  @spec cast(term()) :: {:ok, non_neg_integer()} | :error
  def cast(minutes) when is_integer(minutes) and minutes >= 0, do: {:ok, minutes}
  def cast(_minutes), do: :error

  @impl Ecto.Type
  @spec dump(term()) :: {:ok, Postgrex.Interval.t()} | :error
  def dump(minutes) when is_integer(minutes) and minutes >= 0,
    do: {:ok, %Postgrex.Interval{secs: minutes * 60}}

  def dump(_minutes), do: :error

  @impl Ecto.Type
  @spec load(term()) :: {:ok, non_neg_integer()} | :error
  def load(%Postgrex.Interval{months: 0, days: days, secs: secs}),
    do: {:ok, days * 24 * 60 + div(secs, 60)}

  def load(_interval), do: :error
end
