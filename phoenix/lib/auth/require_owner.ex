defmodule Calendex.Auth.RequireOwner do
  @moduledoc """
  The admin guard (auth §I, auth:V2, .:V11): without the owner's session,
  or with one signed in 14 days ago or more, a request gets 303 /login
  before any action runs. An admin controller
  `plug Calendex.Auth.RequireOwner`; an admin LiveView
  `on_mount Calendex.Auth.RequireOwner`, which answers the first, HTTP
  render with the same 303 and refuses the socket mount alike. CSRF is
  the browser pipeline's (CalendexWeb.Router).
  """
  @behaviour Plug

  import Plug.Conn

  alias Calendex.Auth
  alias Phoenix.LiveView

  @login "/login"

  @doc false
  @impl Plug
  @spec init(term()) :: term()
  def init(opts), do: opts

  @doc "Passes the owner's request on; halts any other with 303 /login."
  @impl Plug
  @spec call(Plug.Conn.t(), term()) :: Plug.Conn.t()
  def call(conn, _opts) do
    session = get_session(conn)

    case Auth.owner?(session) do
      true ->
        conn

      false ->
        conn
        |> put_status(:see_other)
        |> Phoenix.Controller.redirect(to: @login)
        |> halt()
    end
  end

  @doc "LiveView mount hook: continues for the owner; halts any other with 303 /login."
  @spec on_mount(:default, map() | :not_mounted_at_router, map(), LiveView.Socket.t()) ::
          {:cont | :halt, LiveView.Socket.t()}
  def on_mount(:default, _params, session, socket) do
    case Auth.owner?(session) do
      true -> {:cont, socket}
      false -> {:halt, LiveView.redirect(socket, to: @login, status: 303)}
    end
  end
end
