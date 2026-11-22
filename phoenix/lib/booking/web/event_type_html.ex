defmodule Calendex.Booking.Web.EventTypeHTML do
  @moduledoc """
  `GET /` (root §I): `#event-types`, rows `#event-type-<slug>` each
  linking `/<slug>`; none: `#no-event-types` (booking README).
  """
  use CalendexWeb, :html

  @doc "The active event types, or that there are none."
  @spec index(map()) :: Phoenix.LiveView.Rendered.t()
  def index(assigns) do
    ~H"""
    <main>
      <h1>Book a meeting</h1>
      <p :if={@offerings == []} id="no-event-types">Nothing to book right now.</p>
      <ul :if={@offerings != []} id="event-types">
        <li :for={offering <- @offerings} id={"event-type-#{offering.slug}"}>
          <a href={"/#{offering.slug}"}>{offering.name}</a>
          {offering.duration_min} min
        </li>
      </ul>
    </main>
    """
  end
end
