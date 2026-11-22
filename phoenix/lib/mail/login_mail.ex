defmodule Calendex.Mail.LoginMail do
  @moduledoc "The owner's magic link (root §I mail, .:V9): plain text, from the owner."

  import Swoosh.Email

  alias Calendex.Mail
  alias Calendex.Mail.Login

  @subject "Your calendex sign-in link"
  @expiry "The link works once, within 15 minutes. If you did not ask for it, ignore this mail."

  @doc "One message to the login's address with its link."
  @spec build(Login.t()) :: Swoosh.Email.t()
  def build(%Login{email: email, url: url}) do
    new()
    |> from(Mail.owner_email())
    |> to(email)
    |> subject(@subject)
    |> text_body("Sign in to calendex: #{url}\n\n#{@expiry}\n")
  end
end
