defmodule Calendex.Reminder do
  @moduledoc """
  The reminder node: 24 h reminder scheduling and its job.
  Its boundary deps are the hub graph's (phoenix/lib C1) plus the core and
  web shells, which name no node (phoenix C2).
  """
  use Boundary, top_level?: true, deps: [Calendex.Booking, Calendex.Mail, Calendex, CalendexWeb]
end
