defmodule Calendex.Booking.Web.Pages do
  @moduledoc """
  What every booker controller shares (booking README pages): the problem
  page each refusal renders (404, 409, 410, 422 for a reschedule, 503),
  the 303 back and the booker's zone. Public pages: no
  session needed, CSRF checked on every POST by the router's browser
  pipeline (.:V11).
  """
  import Plug.Conn
  import Phoenix.Controller

  alias Calendex.Availability
  alias Calendex.Booking.Web.ProblemHTML
  alias Calendex.Booking.Zone

  @messages %{
    not_found:
      "There is nothing here. The link may be mistyped, or the event type is no longer offered.",
    gone: "This booking has started, so its link no longer works.",
    taken: "That time is no longer free. Pick another one.",
    google:
      "The calendar cannot be reached right now, so nothing was booked. Try again in a moment.",
    start_at: "That start time is not a valid time."
  }

  @statuses %{
    not_found: :not_found,
    gone: :gone,
    taken: :conflict,
    google: :service_unavailable,
    start_at: :unprocessable_entity
  }

  @typedoc "A refusal the problem page names."
  @type problem :: :not_found | :gone | :taken | :google | :start_at

  @doc "The problem page of that refusal, with its status (booking README)."
  @spec problem(Plug.Conn.t(), problem()) :: Plug.Conn.t()
  def problem(conn, key) do
    conn
    |> put_status(Map.fetch!(@statuses, key))
    |> put_view(html: ProblemHTML)
    |> render(:show, message: Map.fetch!(@messages, key), page_title: "Calendex")
  end

  @doc "303 to that path."
  @spec see_other(Plug.Conn.t(), String.t()) :: Plug.Conn.t()
  def see_other(conn, path) do
    conn
    |> put_status(:see_other)
    |> redirect(to: path)
  end

  @doc "The `tz` param when it names a zone, else `default`: the owner's zone (root §I)."
  @spec zone(term(), String.t() | nil) :: String.t()
  def zone(tz, default \\ nil), do: Zone.name(tz) || default || Availability.time_zone()
end
