defmodule Calendex.Availability.Values.Question do
  @moduledoc """
  One booker question (root §I `answers[<q>]`, `<q>` = `key`): `key`
  matches `[a-z0-9_]+`, `label` is the text shown, `required` a boolean.
  """

  @enforce_keys [:key, :label, :required]
  defstruct @enforce_keys

  @type t :: %__MODULE__{key: String.t(), label: String.t(), required: boolean()}
end
