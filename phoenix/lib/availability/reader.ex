defmodule Calendex.Availability.Reader do
  @moduledoc """
  What `Calendex.Availability` hands other nodes (availability §I): the
  owner's zone, event types as `Offering`s and their `Schedule`. The
  facade delegates here, so the facade stays its boundary's manifest.
  """

  alias Calendex.Availability.EventType
  alias Calendex.Availability.Hours
  alias Calendex.Availability.Settings
  alias Calendex.Availability.Values.Offering
  alias Calendex.Availability.Values.Schedule

  @doc "See `Calendex.Availability.time_zone/0`."
  @spec time_zone() :: String.t()
  defdelegate time_zone, to: Settings

  @doc "See `Calendex.Availability.event_types/0`."
  @spec event_types() :: [Offering.t()]
  defdelegate event_types, to: EventType, as: :offerings

  @doc "See `Calendex.Availability.event_type/1`."
  @spec event_type(term()) :: Offering.t() | nil
  def event_type(slug) when is_binary(slug), do: EventType.offering(slug)
  def event_type(_slug), do: nil

  @doc "See `Calendex.Availability.event_type_by_id/1`."
  @spec event_type_by_id(term()) :: Offering.t() | nil
  def event_type_by_id(id) when is_integer(id), do: EventType.offering_by_id(id)
  def event_type_by_id(_id), do: nil

  @doc "See `Calendex.Availability.rules/2`."
  @spec rules(Offering.t(), DateTime.t()) :: Schedule.t()
  def rules(offering, now), do: Hours.schedule(offering, Settings.time_zone(), now)
end
