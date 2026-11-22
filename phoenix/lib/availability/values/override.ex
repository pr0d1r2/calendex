defmodule Calendex.Availability.Values.Override do
  @moduledoc """
  One date override (availability §I `date_overrides`, .:V3): on `date`
  (a local date in `Calendex.Availability.time_zone/0`), kind `:add`
  opens and `:remove` closes `start_time`..`end_time`, `"HH:MM"`
  wall-clock, end exclusive (.:V4). Remove wins over both.
  """

  @enforce_keys [:date, :start_time, :end_time, :kind]
  defstruct @enforce_keys

  @type t :: %__MODULE__{
          date: Date.t(),
          start_time: String.t(),
          end_time: String.t(),
          kind: :add | :remove
        }
end
