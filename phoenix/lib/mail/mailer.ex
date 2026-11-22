defmodule Calendex.Mail.Mailer do
  @moduledoc """
  The node's Swoosh mailer. Its adapter is SMTP (config/config.exs, the
  test adapter in config/test.exs); `Calendex.Mail` passes the relay from
  `SMTP_URL` on every delivery (.:C7).
  """
  use Swoosh.Mailer, otp_app: :calendex
end
