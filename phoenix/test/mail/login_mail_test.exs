defmodule Calendex.Mail.LoginMailTest do
  use ExUnit.Case, async: true

  import Calendex.Mail.Factory

  alias Calendex.Mail.LoginMail

  # mail:V2: recipient, subject and body tokens.
  setup do
    login = build(:mail_login)
    %{email: LoginMail.build(login)}
  end

  test "goes to the login address, from the owner", %{email: email} do
    assert {email.to, email.from} == {[{"", "owner@example.com"}], {"", "owner@example.com"}}
  end

  test "has a sign-in subject", %{email: email} do
    assert email.subject == "Your calendex sign-in link"
  end

  test "carries the absolute /login/:token link and its limits (.:V9)", %{email: email} do
    assert email.text_body ==
             "Sign in to calendex: http://localhost:3101/login/t0k3n\n\n" <>
               "The link works once, within 15 minutes. " <>
               "If you did not ask for it, ignore this mail.\n"
  end

  test "is plain text only, with no attachment", %{email: email} do
    assert {email.html_body, email.attachments} == {nil, []}
  end
end
