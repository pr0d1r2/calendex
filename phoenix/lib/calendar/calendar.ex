defmodule Calendex.Calendar do
  @moduledoc """
  The calendar node: OAuth connect, encrypted credentials, the fake Google client.
  Its boundary deps are the hub graph's (phoenix/lib C1) plus the core and
  web shells, which name no node (phoenix C2).
  """
  use Boundary, top_level?: true, deps: [Calendex.Auth, Calendex, CalendexWeb]
end
