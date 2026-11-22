defmodule Calendex.Availability.Values.Weekly do
  @moduledoc """
  One weekly range (availability §I `availability_rules`): `weekday`
  0 Sunday .. 6 Saturday (Rails, PostgreSQL and Go count so; Elixir's
  `Date.day_of_week/1` counts 1 Monday .. 7 Sunday, so 7 here is 0);
  `start_time` and `end_time` are `"HH:MM"` wall-clock in
  `Calendex.Availability.time_zone/0`, end exclusive (.:V4).
  """

  @enforce_keys [:weekday, :start_time, :end_time]
  defstruct @enforce_keys

  @type t :: %__MODULE__{weekday: 0..6, start_time: String.t(), end_time: String.t()}
end
