defmodule Calendex.Slots.Query do
  @moduledoc """
  The inputs of `Calendex.Slots.compute/1` (slots §I fn):

  - `offering`: a `Calendex.Availability.Values.Offering` (duration,
    buffers, min notice, horizon);
  - `schedule`: a `Calendex.Availability.Values.Schedule` (owner zone,
    weekly ranges, overrides);
  - `busy`: `{start, end}` `DateTime` pairs, end exclusive, that no padded
    slot may overlap (Google busy as is; bookings padded by their own
    buffers, .:V2);
  - `now`: a `DateTime`;
  - `range`: a `Date.Range`, both ends in, of local dates in `tz`;
  - `tz`: the booker's zone name (root §I `tz`).
  """

  alias Calendex.Availability.Values.Offering
  alias Calendex.Availability.Values.Schedule

  @enforce_keys [:offering, :schedule, :busy, :now, :range, :tz]
  defstruct @enforce_keys

  @type t :: %__MODULE__{
          offering: Offering.t(),
          schedule: Schedule.t(),
          busy: [{DateTime.t(), DateTime.t()}],
          now: DateTime.t(),
          range: Date.Range.t(),
          tz: String.t()
        }
end
