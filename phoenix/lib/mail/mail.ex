defmodule Calendex.Mail do
  @moduledoc """
  The mail node: SMTP delivery, mail templates, the .ics builder.
  Its boundary deps are the hub graph's (phoenix/lib C1) plus the core and
  web shells, which name no node (phoenix C2).
  """
  use Boundary, top_level?: true, deps: [Calendex, CalendexWeb]
end
