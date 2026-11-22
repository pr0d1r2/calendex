defmodule Calendex.Booking.Web.BookingController do
  @moduledoc """
  `POST /:slug/bookings` (root §I): 303 `/b/:token`; 409 when the slot is
  not free now (booking:V2) or another POST took it first (exclusion
  constraint, booking:V1, .:V2); 422 with the slot page again and
  `#errors` for invalid fields; 503 when the fake Google cannot say what
  is busy (.:V5), nothing stored. The booking commits first; `NoticeJob`
  inserts the event and confirms after (.:V6). The raw token is only in
  the Location and, sealed, the job (.:V9).
  """
  use CalendexWeb, :controller

  import Phoenix.LiveView.Controller

  alias Calendex.Availability
  alias Calendex.Booking.Booker
  alias Calendex.Booking.Request
  alias Calendex.Booking.Web.Pages
  alias Calendex.Booking.Web.SlotLive

  @doc "Books the slot for the booker."
  @spec create(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def create(conn, %{"slug" => slug} = params) do
    case Availability.event_type(slug) do
      nil ->
        Pages.problem(conn, :not_found)

      offering ->
        request = Request.new(params)

        offering
        |> Booker.place(request, DateTime.utc_now())
        |> respond(conn, slug, request)
    end
  end

  defp respond({:ok, token}, conn, _slug, _request), do: Pages.see_other(conn, "/b/" <> token)

  defp respond({:invalid, reasons}, conn, slug, request) do
    session = %{
      "slug" => slug,
      "tz" => Request.zone(request),
      "form" => %{"name" => request.name, "email" => request.email, "answers" => request.answers},
      "errors" => reasons
    }

    conn
    |> put_status(:unprocessable_entity)
    |> live_render(SlotLive, session: session)
  end

  defp respond({:error, refusal}, conn, _slug, _request), do: Pages.problem(conn, refusal)
end
