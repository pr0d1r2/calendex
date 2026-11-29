defmodule Calendex.Booking.Web.RescheduleController do
  @moduledoc """
  `GET /b/:token/reschedule`: the slot page of the booking's event type,
  its own slot counted free, in the `tz` param's zone, else the
  booking's. `POST` with `start_at`: 303 `/b/:token`; 409 when not free
  (booking:V2) or taken meanwhile (booking:V1); 422 for a start that is
  not ISO 8601; 503 when the fake Google fails (.:V5). Same UID,
  SEQUENCE + 1; `NoticeJob` moves the event and mails (.:V7). An event
  type gone is 404; a cancelled booking cannot move, even one cancelled
  while this request ran (.:V9): 303 `/b/:token` (booking README).
  """
  use CalendexWeb, :controller

  alias Calendex.Availability
  alias Calendex.Booking.Booker
  alias Calendex.Booking.Record
  alias Calendex.Booking.Web.Pages
  alias Calendex.Booking.Web.RescheduleHTML
  alias Calendex.Booking.Week

  plug Calendex.Booking.Web.FindBooking
  plug :find_offering
  plug :still_active
  plug :put_view, html: RescheduleHTML

  @doc "The slot page for a new time."
  @spec new(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def new(conn, params) do
    %{booking: booking, offering: offering} = conn.assigns
    zone = Pages.zone(params["tz"], booking.tz)
    week = Week.of(offering, zone, params["week"], except: booking.id)
    render(conn, :new, week: week, page_title: "Reschedule - Calendex")
  end

  @doc "Moves the booking to `start_at`."
  @spec create(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def create(conn, params) do
    %{booking: booking, offering: offering, token: token} = conn.assigns

    case Booker.reschedule(booking, offering, params["start_at"], token, DateTime.utc_now()) do
      done when done in [:ok, {:error, :cancelled}] -> Pages.see_other(conn, "/b/" <> token)
      {:error, refusal} -> Pages.problem(conn, refusal)
    end
  end

  # The booking's event type, switched off or not; gone is 404.
  defp find_offering(conn, _opts) do
    case Availability.event_type_by_id(conn.assigns.booking.event_type_id) do
      nil ->
        conn
        |> Pages.problem(:not_found)
        |> halt()

      offering ->
        assign(conn, :offering, offering)
    end
  end

  defp still_active(conn, _opts) do
    case Record.cancelled?(conn.assigns.booking) do
      true ->
        conn
        |> Pages.see_other("/b/" <> conn.assigns.token)
        |> halt()

      false ->
        conn
    end
  end
end
