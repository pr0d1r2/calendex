defmodule Calendex.Availability do
  @moduledoc """
  The availability node: event types, weekly rules, date overrides and their admin pages.
  Its boundary deps are the hub graph's (phoenix/lib C1) plus the core and
  web shells, which name no node (phoenix C2).
  """
  use Boundary, top_level?: true, deps: [Calendex.Auth, Calendex, CalendexWeb]
end
