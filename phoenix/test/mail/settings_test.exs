defmodule Calendex.Mail.SettingsTest do
  use ExUnit.Case, async: true

  alias Calendex.Mail.Settings

  test "owner_email/0 is CALENDEX_OWNER_EMAIL, read at boot (contract default)" do
    assert Settings.owner_email() == "owner@example.com"
  end

  test "smtp_settings/0 is SMTP_URL, Mailpit by default (.:C7)" do
    assert Settings.smtp_settings() == [relay: "localhost", port: 1025]
  end
end
