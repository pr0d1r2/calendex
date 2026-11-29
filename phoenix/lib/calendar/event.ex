defmodule Calendex.Calendar.Event do
  @moduledoc """
  A calendar event Google holds (calendar §I): its id, for update and
  delete, and its Meet link (.:V6), nil when Google made none. A reply
  without an id is malformed: an error, retried like any (.:V6).
  """
  alias Calendex.Calendar.Error

  @enforce_keys [:id, :meet_url]
  defstruct @enforce_keys

  @type t :: %__MODULE__{id: String.t(), meet_url: String.t() | nil}

  @doc "The event of a Google events resource; an error when it names no event."
  @spec from(term()) :: {:ok, t()} | {:error, Error.t()}
  def from(%{"id" => id} = json) when is_binary(id) and id != "",
    do: {:ok, %__MODULE__{id: id, meet_url: json["hangoutLink"]}}

  def from(_json), do: {:error, %Error{message: "Google answered no event"}}
end
