defmodule Calendex.Booking do
  @moduledoc """
  The booking node: bookings, booker pages, the event-insert job.
  Its boundary deps are the hub graph's (phoenix/lib C1) plus the core and
  web shells, which name no node (phoenix C2).
  """
  use Boundary,
    top_level?: true,
    deps: [
      Calendex.Auth,
      Calendex.Availability,
      Calendex.Slots,
      Calendex.Calendar,
      Calendex.Mail,
      Calendex,
      CalendexWeb
    ]
end
