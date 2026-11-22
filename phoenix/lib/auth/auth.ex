defmodule Calendex.Auth do
  @moduledoc """
  The auth node: magic-link sign-in, owner session, CSRF, the admin guard.
  Its boundary deps are the hub graph's (phoenix/lib C1) plus the core and
  web shells, which name no node (phoenix C2).
  """
  use Boundary, top_level?: true, deps: [Calendex.Mail, Calendex, CalendexWeb]
end
