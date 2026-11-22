defmodule Calendex.Availability.Values.Offering do
  @moduledoc """
  An event type as the booker side sees it (availability §I): what slots
  computes with (.:V3) and booking shows. Minutes and days as stored;
  `questions` a list of `Calendex.Availability.Values.Question`. A plain value,
  never the record behind it.
  """

  alias Calendex.Availability.Values.Question

  @enforce_keys [
    :id,
    :slug,
    :name,
    :duration_min,
    :buffer_before_min,
    :buffer_after_min,
    :min_notice_min,
    :horizon_days,
    :questions
  ]
  defstruct @enforce_keys

  @type t :: %__MODULE__{
          id: pos_integer(),
          slug: String.t(),
          name: String.t(),
          duration_min: pos_integer(),
          buffer_before_min: non_neg_integer(),
          buffer_after_min: non_neg_integer(),
          min_notice_min: non_neg_integer(),
          horizon_days: pos_integer(),
          questions: [Question.t()]
        }
end
