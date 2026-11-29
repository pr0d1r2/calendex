defmodule Calendex.Auth.SessionController do
  @moduledoc """
  Owner sign-in by magic link (root §I `/login`, auth:V1, .:V9). The
  session is Phoenix's signed cookie; it holds only the owner's sign-in
  time, which `Calendex.Auth.owner?/2` honours for 14 days (.:V11).
  """
  use CalendexWeb, :controller

  alias Calendex.Auth
  alias Calendex.Auth.LoginToken
  alias Calendex.Auth.MagicLinkJob

  @title "Sign in - Calendex"
  @sent "If that is the owner's address, a sign-in link is on its way. " <>
          "It works once, within 15 minutes."
  @gone "That sign-in link is used, expired or unknown. Ask for a new one."

  @doc "GET /login: the email form, with the notice a redirect left."
  @spec new(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def new(conn, _params) do
    render_form(conn, Phoenix.Flash.get(conn.assigns.flash, :info))
  end

  @doc """
  POST /login: one answer for every address; the job alone decides whether
  a link goes out, so no response tells the owner's apart.
  """
  @spec create(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def create(conn, params) do
    %{"email" => email(params)}
    |> MagicLinkJob.new()
    |> Oban.insert!()

    conn
    |> put_flash(:info, @sent)
    |> see_other("/login")
  end

  @doc "GET /login/:token: a fresh session for the owner, once per link; else 410."
  @spec show(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def show(conn, %{"token" => token}) do
    case LoginToken.redeem(token) do
      true ->
        conn
        |> reset_session()
        |> put_session(Auth.session_key(), Map.fetch!(Auth.session(), Auth.session_key()))
        |> see_other("/admin")

      false ->
        conn
        |> put_status(:gone)
        |> render_form(@gone)
    end
  end

  @doc "POST /logout: the session ends, whoever held it (CSRF-checked, .:V11)."
  @spec delete(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def delete(conn, _params) do
    conn
    |> reset_session()
    |> see_other("/login")
  end

  defp render_form(conn, notice), do: render(conn, :new, page_title: @title, notice: notice)

  defp email(%{"email" => email}) when is_binary(email), do: email
  defp email(_params), do: ""

  # Rails' reset_session: a new cookie with nothing in it, CSRF token included.
  defp reset_session(conn) do
    delete_csrf_token()

    conn
    |> configure_session(renew: true)
    |> clear_session()
  end

  defp see_other(conn, path) do
    conn
    |> put_status(:see_other)
    |> redirect(to: path)
  end
end
