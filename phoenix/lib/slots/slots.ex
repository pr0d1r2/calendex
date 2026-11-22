defmodule Calendex.Slots do
  @moduledoc """
  The slots node: pure slot computation.
  Its boundary deps are the hub graph's (phoenix/lib C1) plus the core and
  web shells, which name no node (phoenix C2).
  """
  use Boundary, top_level?: true, deps: [Calendex.Availability, Calendex, CalendexWeb]
end
