defmodule Calendex.Slots do
  @moduledoc """
  The slots node: pure slot computation (slots §I fn), no DB, no HTTP, no
  clock read. Booking gathers the inputs (availability's values,
  calendar's busy intervals, its own bookings) into a
  `Calendex.Slots.Query`; `compute/1` answers the free slot starts (.:V3,
  .:V4). `rails/packs/slots/README.md` holds the readings every build
  copies; `README.md` here the Phoenix choices.

  Its boundary deps are the hub graph's (phoenix/lib C1) plus the core and
  web shells, which name no node (phoenix C2).
  """
  use Boundary,
    top_level?: true,
    deps: [Calendex.Availability, Calendex, CalendexWeb],
    exports: [Query]

  alias Calendex.Slots.Computation
  alias Calendex.Slots.Query

  @doc "The free slot starts of `query`: UTC `DateTime`s, ascending."
  @spec compute(Query.t()) :: [DateTime.t()]
  defdelegate compute(query), to: Computation, as: :starts
end
