defmodule Calendex.Availability do
  @moduledoc """
  The availability node: event types, weekly rules, date overrides and
  their admin pages. Other nodes read event types and the owner's hours
  through these functions and the plain values under
  `Calendex.Availability.Values` (`Offering`, `Question`, `Schedule`,
  `Weekly`, `Override`), never the records behind them (availability §I).
  The router mounts the controllers under `Calendex.Availability.Web`.

  Its boundary deps are the hub graph's (phoenix/lib C1) plus the core and
  web shells, which name no node (phoenix C2).
  """
  use Boundary,
    top_level?: true,
    deps: [Calendex.Auth, Calendex, CalendexWeb],
    exports: [{Values, :all}, {Web, :all}]

  alias Calendex.Availability.Reader
  alias Calendex.Availability.Values.Offering
  alias Calendex.Availability.Values.Schedule

  @doc """
  The owner's zone (root §I `CALENDEX_TIME_ZONE`, default
  `Europe/Warsaw`, .:V4): every stored rule and override is wall-clock
  time in it. Read once at boot; an unknown zone stops the boot.
  """
  # binary(), not String.t(): every module named here counts against
  # Credo's ModuleDependencies, and the Boundary manifest holds six.
  @spec time_zone() :: binary()
  defdelegate time_zone, to: Reader

  @doc "Active event types as `Offering`s, by name (root §I `/`)."
  @spec event_types() :: [Offering.t()]
  defdelegate event_types, to: Reader

  @doc "The active event type at `/:slug`, or nil."
  @spec event_type(term()) :: Offering.t() | nil
  defdelegate event_type(slug), to: Reader

  @doc "Any event type by id, active or not (a booking keeps its own), or nil."
  @spec event_type_by_id(term()) :: Offering.t() | nil
  defdelegate event_type_by_id(id), to: Reader

  @doc """
  The owner's hours for an `Offering` (availability §I
  `rules(event_type)`, .:V3): a `Schedule` with every weekly range and
  the overrides on the dates a slot of it can fall on, today to today +
  `horizon_days`, today taken in the owner's zone at `now`.
  """
  @spec rules(Offering.t(), DateTime.t()) :: Schedule.t()
  defdelegate rules(offering, now \\ DateTime.utc_now()), to: Reader
end
