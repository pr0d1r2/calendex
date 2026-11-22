defmodule Calendex.Availability.Hours do
  @moduledoc """
  The owner's hours for one event type (availability §I
  `rules(event_type)`, .:V3): every weekly range, and the overrides from
  today to today + `horizon_days`, today taken in the owner's zone. Times
  stay wall-clock `"HH:MM"` (.:V4); turning them into UTC is slots'.
  """

  alias Calendex.Availability.AvailabilityRule
  alias Calendex.Availability.DateOverride
  alias Calendex.Availability.Values.Offering
  alias Calendex.Availability.Values.Schedule

  @doc "The `Schedule` of `offering` in `zone`, as of `now`."
  @spec schedule(Offering.t(), String.t(), DateTime.t()) :: Schedule.t()
  def schedule(%Offering{horizon_days: horizon_days}, zone, now) do
    today = local_date(now, zone)

    %Schedule{
      time_zone: zone,
      weekly: Enum.map(AvailabilityRule.listed(), &AvailabilityRule.to_weekly/1),
      overrides: DateOverride.between(today, Date.add(today, horizon_days))
    }
  end

  defp local_date(now, zone) do
    now
    |> DateTime.shift_zone!(zone, Tz.TimeZoneDatabase)
    |> DateTime.to_date()
  end
end
