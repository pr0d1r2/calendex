defmodule Calendex.Booking.Web.Days do
  @moduledoc """
  The 7 days of a slot week (booking README pages), shared by the slot
  page and the reschedule page: `#time-zone`, `#google-notice` when the
  fake Google failed (.:V5), `#previous-week` and `#next-week` links (same
  `tz`), one `<section id="day-YYYY-MM-DD">` per date and each slot a
  submit `<button name="start_at" id="slot-<unix>">` showing the local
  `HH:MM` (root §I, .:V1).
  """
  use CalendexWeb, :html

  alias Calendex.Booking.Web.Clock
  alias Calendex.Booking.Week

  attr :week, Week, required: true
  attr :path, :string, required: true

  @doc "The week's days and slots, its zone and the week links."
  @spec days(map()) :: Phoenix.LiveView.Rendered.t()
  def days(assigns) do
    assigns =
      assign(assigns,
        previous: link(assigns.path, Week.previous(assigns.week), assigns.week.tz),
        following: link(assigns.path, Week.following(assigns.week), assigns.week.tz),
        days: Week.days(assigns.week)
      )

    ~H"""
    <p id="time-zone">Times in {@week.tz}</p>
    <p :if={@week.google_down} id="google-notice">
      The owner's calendar cannot be reached; these times may include busy ones.
    </p>
    <nav id="week-nav">
      <a href={@previous} id="previous-week">Previous week</a>
      <a href={@following} id="next-week">Next week</a>
    </nav>
    <section :for={{date, starts} <- @days} id={"day-#{Date.to_iso8601(date)}"}>
      <h2>{Clock.day(date)}</h2>
      <p :if={starts == []}>No free times</p>
      <button
        :for={start <- starts}
        type="submit"
        name="start_at"
        value={utc(start)}
        id={"slot-#{DateTime.to_unix(start)}"}
      >
        {Clock.clock(start)}
      </button>
    </section>
    """
  end

  @doc "The week page link for a first date in a zone: Rails' sorted `to_query`."
  @spec link(String.t(), Date.t(), String.t()) :: String.t()
  def link(path, first, zone) do
    path <> "?" <> URI.encode_query(tz: zone, week: Date.to_iso8601(first))
  end

  # The slot's start as the booking POST takes it: ISO 8601 UTC, whole seconds.
  defp utc(start) do
    start
    |> DateTime.shift_zone!("Etc/UTC")
    |> DateTime.truncate(:second)
    |> DateTime.to_iso8601()
  end
end
