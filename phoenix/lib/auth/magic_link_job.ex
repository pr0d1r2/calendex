defmodule Calendex.Auth.MagicLinkJob do
  @moduledoc """
  Mails a magic link when the address is the owner's (auth:V1, .:V9).
  POST /login enqueues this for every address, so the request does the
  same work, and answers alike, whoever asks; the raw token exists only
  inside this job and the mail, never in the job table. One attempt, as
  the Rails job has no retry: the owner asks again.
  """
  use Oban.Worker, queue: :auth_magic_link, max_attempts: 1

  alias Calendex.Auth.LoginToken
  alias Calendex.Mail
  alias Calendex.Mail.Login
  alias CalendexWeb.Endpoint

  @doc "Issues a token and mails its link to the owner; nothing otherwise."
  @impl Oban.Worker
  @spec perform(Oban.Job.t()) :: :ok
  def perform(%Oban.Job{args: %{"email" => email}}) do
    if owner?(email) do
      url = Endpoint.url() <> "/login/" <> LoginToken.issue()
      Mail.deliver(:magic_link, %Login{email: Mail.owner_email(), url: url})
    end

    :ok
  end

  defp owner?(email), do: normalize(email) == normalize(Mail.owner_email())

  defp normalize(email) do
    email
    |> String.trim()
    |> String.downcase()
  end
end
