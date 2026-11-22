defmodule Calendex.Booking do
  @moduledoc """
  The booking node: bookings, booker pages, the event-insert job. Other
  nodes (reminder, phoenix/lib C1) read bookings through these functions
  as summary values or mail's `Calendex.Mail.Booking`,
  never the records, and follow changes through the `:telemetry` events
  of `events/0`. The router mounts the controllers and the LiveView under
  `Calendex.Booking.Web`. `rails/packs/booking/README.md` holds the
  readings every build copies; `README.md` here the Phoenix choices.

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
    ],
    exports: [{Web, :all}]

  alias Calendex.Booking.Lookup

  @typedoc """
  A booking as other nodes see it (`Calendex.Booking.Summary`): `id`,
  `event_type_id`, `start_at`, `end_at` (UTC), `name`, `email`, `tz`,
  `created_at`, `cancelled_at` (nil while active). Read its fields; the
  struct module itself is not exported (README).
  """
  @type summary :: Lookup.summary()

  @doc "The booking with that id as a `summary()`, or nil."
  @spec find(term()) :: summary() | nil
  defdelegate find(id), to: Lookup

  @doc """
  The booking with that id as mail sends it: a `Calendex.Mail.Booking`
  without the `/b/:token` link, which only the booker holds (.:V9), or nil.
  """
  @spec mail(term()) :: Lookup.mail() | nil
  defdelegate mail(id), to: Lookup

  @doc "Active bookings starting in `[from, to)`, as `Summary`s, by start."
  @spec upcoming(Lookup.time(), Lookup.time()) :: [summary()]
  defdelegate upcoming(from, to), to: Lookup

  @doc "Whether a `summary()` is still on (not cancelled)."
  @spec active?(summary()) :: boolean()
  defdelegate active?(summary), to: Lookup

  @doc """
  The `:telemetry` event announced after each committed change, metadata
  `%{id: id}`: `:booked`, `:rescheduled`, `:cancelled` (Rails
  `Booking::EVENTS`).
  """
  @spec events() :: Lookup.names()
  defdelegate events, to: Lookup
end
