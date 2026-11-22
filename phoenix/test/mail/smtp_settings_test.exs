defmodule Calendex.Mail.SmtpSettingsTest do
  use ExUnit.Case, async: true

  alias Calendex.Mail.SmtpSettings

  test "reads host and port" do
    assert SmtpSettings.parse("smtp://localhost:1025") == [relay: "localhost", port: 1025]
  end

  test "reads decoded credentials when the URL names them" do
    assert SmtpSettings.parse("smtp://me%40x:p%2Fw@mail.test:2525") ==
             [relay: "mail.test", port: 2525, username: "me@x", password: "p/w"]
  end

  test "reads a user without a password, and no port when none is named" do
    assert SmtpSettings.parse("smtp://me@mail.test") == [relay: "mail.test", username: "me"]
  end
end
