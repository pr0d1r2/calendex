defmodule Calendex.Calendar.Call do
  @moduledoc """
  One calendar API call as the connected owner, at `GOOGLE_API_BASE`. A
  401 gets one refresh grant and one retry, each its own request with its
  own 2 s; whatever the retry answers, a second 401 included, is final, so
  it never loops (calendar:V2, calendar:V3, .:V10). `expires_at` is
  stored, not consulted: the refresh is reactive.
  """
  alias Calendex.Calendar.Credential
  alias Calendex.Calendar.Error
  alias Calendex.Calendar.Http
  alias Calendex.Calendar.Http.Reply
  alias Calendex.Calendar.Oauth
  alias Calendex.Calendar.Settings

  @doc """
  The 2xx JSON of `verb` on `path` below `/calendar/v3`, with a JSON body
  (nil sends none), as the credential's owner.
  """
  @spec request(Credential.t(), :post | :patch | :delete, String.t(), term()) ::
          {:ok, term()} | {:error, Error.t()}
  def request(credential, verb, path, body) do
    settings = Settings.get()
    request = Http.json(verb, settings.api_base <> "/calendar/v3" <> path, body)

    case attempt(request, credential, settings) do
      {:ok, %Reply{status: 401}} -> refreshed(request, credential, settings)
      {:ok, reply} -> Reply.body(reply)
      {:error, error} -> {:error, error}
    end
  end

  # The request again after one refresh of the access token.
  defp refreshed(request, credential, settings) do
    with {:ok, token} <- Oauth.refresh(credential.refresh_token),
         {:ok, renewed} <- renew(credential, token),
         {:ok, reply} <- attempt(request, renewed, settings) do
      Reply.body(reply)
    end
  end

  defp renew(credential, token) do
    case Credential.renew(credential, token) do
      {:ok, renewed} ->
        {:ok, renewed}

      {:error, %{errors: [id: _gone]}} ->
        {:error, %Error{message: "Google calendar disconnected"}}

      {:error, _changeset} ->
        {:error, %Error{message: "Google answered no access token"}}
    end
  end

  # The request sent with the credential's access token.
  defp attempt(request, credential, settings) do
    request
    |> Http.bearer(credential.access_token)
    |> Http.perform(settings.timeout)
  end
end
