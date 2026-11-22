defmodule Calendex.Calendar.Oauth do
  @moduledoc """
  Google OAuth for the owner (root §I connect & callback, .:V10): the
  authorize URL, the code exchange, the refresh grant and revoke, at
  `GOOGLE_OAUTH_BASE` with `GOOGLE_CLIENT_ID` and `GOOGLE_CLIENT_SECRET`.
  """
  alias Calendex.Calendar.Error
  alias Calendex.Calendar.Http
  alias Calendex.Calendar.Http.Reply
  alias Calendex.Calendar.Settings

  @scope "https://www.googleapis.com/auth/calendar.events https://www.googleapis.com/auth/calendar.freebusy"

  # The fixed authorize parameters: a code, offline access, and consent
  # every time, so Google always sends a refresh token.
  @authorize [
    access_type: "offline",
    prompt: "consent",
    response_type: "code",
    scope: @scope
  ]

  @doc "The fixed authorize parameters (`response_type`, `scope`, `access_type`, `prompt`)."
  @spec authorize_params() :: keyword()
  def authorize_params, do: @authorize

  @doc """
  Where the owner consents. `state` comes back on the callback; a
  `login_hint` is passed on (the fake Google's `expired` hint yields an
  expired access token, for trying the refresh). Keys sorted, as Rails'
  `to_query`.
  """
  @spec authorize_url(String.t(), String.t() | nil) :: String.t()
  def authorize_url(state, login_hint \\ nil) do
    settings = Settings.get()
    mine = [client_id: settings.client_id, redirect_uri: settings.redirect_uri, state: state]

    query =
      @authorize
      |> Keyword.merge(mine)
      |> Keyword.put(:login_hint, login_hint)
      |> Enum.reject(fn {_key, value} -> is_nil(value) end)
      |> Enum.sort()
      |> URI.encode_query()

    settings.oauth_base <> "/o/oauth2/v2/auth?" <> query
  end

  @doc "The token response for the callback's code."
  @spec exchange(String.t()) :: {:ok, map()} | {:error, Error.t()}
  def exchange(code) do
    redirect_uri = Settings.get().redirect_uri
    token(grant_type: "authorization_code", code: code, redirect_uri: redirect_uri)
  end

  @doc "A token response with a fresh access token (calendar:V2)."
  @spec refresh(String.t()) :: {:ok, map()} | {:error, Error.t()}
  def refresh(refresh_token), do: token(grant_type: "refresh_token", refresh_token: refresh_token)

  @doc "Revokes a token at Google."
  @spec revoke(String.t()) :: {:ok, term()} | {:error, Error.t()}
  def revoke(token), do: post("/revoke", token: token)

  # A token grant with the client's id and secret.
  defp token(fields) do
    settings = Settings.get()
    client = [client_id: settings.client_id, client_secret: settings.client_secret]

    case post("/token", client ++ fields) do
      {:ok, %{} = token} -> {:ok, token}
      {:ok, _other} -> {:error, %Error{message: "Google answered no token"}}
      {:error, error} -> {:error, error}
    end
  end

  # A form POST to the OAuth base; the 2xx body, else an error.
  defp post(path, fields) do
    settings = Settings.get()
    request = Http.form(settings.oauth_base <> path, fields)

    with {:ok, reply} <- Http.perform(request, settings.timeout) do
      Reply.body(reply)
    end
  end
end
