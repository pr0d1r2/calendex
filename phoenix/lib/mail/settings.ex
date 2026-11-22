defmodule Calendex.Mail.Settings do
  @moduledoc """
  The node's settings from root §I env (`CALENDEX_OWNER_EMAIL`,
  `SMTP_URL`), read once at boot by config/runtime.exs, so no code reads
  the environment at run time.
  """

  alias Calendex.Mail.SmtpSettings

  @doc "See `Calendex.Mail.owner_email/0`."
  @spec owner_email() :: String.t()
  def owner_email, do: Keyword.fetch!(settings(), :owner_email)

  @doc "The relay, port and credentials of `SMTP_URL` (.:C7)."
  @spec smtp_settings() :: keyword()
  def smtp_settings do
    settings()
    |> Keyword.fetch!(:smtp_url)
    |> SmtpSettings.parse()
  end

  defp settings, do: Application.fetch_env!(:calendex, Calendex.Mail)
end
