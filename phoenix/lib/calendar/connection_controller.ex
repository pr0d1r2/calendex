defmodule Calendex.Calendar.ConnectionController do
  @moduledoc """
  The owner connects and disconnects Google Calendar (root §I
  `/admin/calendar`, calendar:T1). Every action, the OAuth callback
  included, needs the owner session (.:V11): the state the callback checks
  lives in that session (calendar:V1, .:V10).
  """
  use CalendexWeb, :controller

  alias Calendex.Calendar.Credential
  alias Calendex.Calendar.Oauth

  plug Calendex.Auth.RequireOwner

  @state_key "calendar_oauth_state"

  @connected "Google Calendar connected."
  @failed "Google did not connect the calendar. Try again."
  @foreign_state "That Google consent did not start from this session. Connect again."
  @disconnected "Google Calendar disconnected."

  @doc "The session key the issued OAuth state lives under."
  @spec state_key() :: String.t()
  def state_key, do: @state_key

  @doc "GET /admin/calendar: connected or not, and the control for the other."
  @spec show(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def show(conn, _params) do
    flash = conn.assigns.flash

    page(conn, :ok,
      notice: Phoenix.Flash.get(flash, :notice),
      alert: Phoenix.Flash.get(flash, :alert)
    )
  end

  @doc """
  GET /admin/calendar/connect: 302 to Google's consent with a fresh
  256-bit state bound to this session. A `login_hint` is passed on.
  """
  @spec new(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def new(conn, params) do
    state =
      32
      |> :crypto.strong_rand_bytes()
      |> Base.url_encode64(padding: false)

    url = Oauth.authorize_url(state, login_hint(params))

    conn
    |> put_session(@state_key, state)
    |> redirect(external: url)
  end

  @doc """
  GET /oauth/callback?code&state: a matching state stores the tokens of the
  code; a missing or other state is 400 and the code is never exchanged.
  The issued state is used up either way.
  """
  @spec create(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def create(conn, params) do
    issued = get_session(conn, @state_key)
    conn = delete_session(conn, @state_key)

    case state_matches?(issued, params["state"]) do
      true -> connect(conn, params["code"])
      false -> page(conn, :bad_request, notice: nil, alert: @foreign_state)
    end
  end

  @doc """
  POST /admin/calendar/disconnect: revokes the refresh token at Google when
  it can and forgets the tokens whatever Google answers.
  """
  @spec delete(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def delete(conn, _params) do
    revoke(Credential.current())
    Credential.delete_all()
    back(conn, :notice, @disconnected)
  end

  defp connect(conn, code) do
    code = to_text(code)

    with {:ok, token} <- Oauth.exchange(code),
         {:ok, _credential} <- Credential.store(token) do
      back(conn, :notice, @connected)
    else
      {:error, _reason} -> back(conn, :alert, @failed)
    end
  end

  # Constant-time compare, against a state this session really issued.
  defp state_matches?(issued, given)
       when is_binary(issued) and issued != "" and is_binary(given) do
    Plug.Crypto.secure_compare(issued, given)
  end

  defp state_matches?(_issued, _given), do: false

  defp login_hint(%{"login_hint" => hint}) when is_binary(hint) and hint != "", do: hint
  defp login_hint(_params), do: nil

  defp to_text(code) when is_binary(code), do: code
  defp to_text(_code), do: ""

  # Best effort: a Google failure must not keep the owner connected.
  defp revoke(nil), do: :ok

  defp revoke(credential) do
    Oauth.revoke(credential.refresh_token)
    :ok
  end

  defp page(conn, status, flashes) do
    conn
    |> put_status(status)
    |> render(
      :show,
      [page_title: "Calendar - Calendex", connected: Credential.exists?()] ++ flashes
    )
  end

  defp back(conn, kind, message) do
    conn
    |> put_flash(kind, message)
    |> put_status(:see_other)
    |> redirect(to: ~p"/admin/calendar")
  end
end
