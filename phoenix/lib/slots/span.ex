defmodule Calendex.Slots.Span do
  @moduledoc """
  A `[from, to)` range of minutes of the owner's local day: a weekly range
  or an override, wall-clock (.:V3, .:V4).
  """

  @enforce_keys [:from, :to]
  defstruct @enforce_keys

  @type t :: %__MODULE__{from: non_neg_integer(), to: non_neg_integer()}

  @doc "The Span of a weekly range or an override (`\"HH:MM\"` times)."
  @spec of(%{start_time: String.t(), end_time: String.t()}) :: t()
  def of(%{start_time: start_time, end_time: end_time}) do
    %__MODULE__{from: minutes(start_time), to: minutes(end_time)}
  end

  @doc "The minutes of the day of `\"HH:MM\"`."
  @spec minutes(String.t()) :: non_neg_integer()
  def minutes(<<hours::binary-size(2), ":", minutes::binary-size(2)>>) do
    String.to_integer(hours) * 60 + String.to_integer(minutes)
  end

  @doc "Whether `other`, starting no earlier, overlaps or touches `span`."
  @spec reaches?(t(), t()) :: boolean()
  def reaches?(%__MODULE__{to: to}, %__MODULE__{from: from}), do: from <= to

  @doc "`span` stretched over `other`, which it reaches."
  @spec join(t(), t()) :: t()
  def join(%__MODULE__{to: to} = span, %__MODULE__{to: other}), do: %{span | to: max(to, other)}

  @doc "Whether `[start, finish)` overlaps `span`; touching ends do not."
  @spec overlaps?(t(), integer(), integer()) :: boolean()
  def overlaps?(%__MODULE__{from: from, to: to}, start, finish), do: start < to and from < finish

  @doc "The slot starts on the grid of `span`: one per `length` from its start, each ending by its end."
  @spec grid(t(), pos_integer()) :: [non_neg_integer()]
  def grid(%__MODULE__{from: from, to: to}, length), do: Enum.to_list(from..(to - length)//length)
end
