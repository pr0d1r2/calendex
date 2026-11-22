defmodule Calendex.Calendar.Event do
  @moduledoc """
  A calendar event Google holds (calendar §I): its id, for update and
  delete, and its Meet link (.:V6), nil when Google made none.
  """
  @enforce_keys [:id, :meet_url]
  defstruct @enforce_keys

  @type t :: %__MODULE__{id: String.t() | nil, meet_url: String.t() | nil}

  @doc "The event of a Google events resource."
  @spec from(term()) :: t()
  def from(%{} = json), do: %__MODULE__{id: json["id"], meet_url: json["hangoutLink"]}
  def from(_json), do: %__MODULE__{id: nil, meet_url: nil}
end
