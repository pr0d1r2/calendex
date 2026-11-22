defmodule Calendex.Availability.Values.Schedule do
  @moduledoc """
  What slots needs to place an event type's slots (availability §I
  `rules(event_type)`, .:V3, .:V4): the zone every time is wall-clock in,
  the weekly ranges (`Calendex.Availability.Values.Weekly`) by weekday then
  start, and the date overrides (`Calendex.Availability.Values.Override`) by date
  then start. Turning them into UTC instants, DST included, is slots'.
  """

  alias Calendex.Availability.Values.Override
  alias Calendex.Availability.Values.Weekly

  @enforce_keys [:time_zone, :weekly, :overrides]
  defstruct @enforce_keys

  @type t :: %__MODULE__{time_zone: String.t(), weekly: [Weekly.t()], overrides: [Override.t()]}
end
