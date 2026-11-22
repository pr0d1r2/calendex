defmodule Calendex.Booking.Web.FindBooking do
  @moduledoc """
  The `/b/:token` pages' guard (root §I, .:V9): finds the booking by the
  SHA-256 of the token and assigns `:booking` and `:token`. Unknown is the
  404 problem page; once the booking started the token is gone, 410
  (booking:V4), for cancel and reschedule too.
  """
  @behaviour Plug

  import Plug.Conn

  alias Calendex.Booking.Bookings
  alias Calendex.Booking.Record
  alias Calendex.Booking.Web.Pages

  @doc false
  @impl Plug
  @spec init(term()) :: term()
  def init(opts), do: opts

  @doc "Assigns the token's booking, or halts with 404 or 410."
  @impl Plug
  @spec call(Plug.Conn.t(), term()) :: Plug.Conn.t()
  def call(%Plug.Conn{path_params: %{"token" => token}} = conn, _opts) do
    token
    |> Bookings.with_token()
    |> found(conn, token)
  end

  defp found(nil, conn, _token), do: refuse(conn, :not_found)

  defp found(booking, conn, token) do
    case Record.started?(booking, DateTime.utc_now()) do
      true ->
        refuse(conn, :gone)

      false ->
        conn
        |> assign(:booking, booking)
        |> assign(:token, token)
    end
  end

  defp refuse(conn, key) do
    conn
    |> Pages.problem(key)
    |> halt()
  end
end
