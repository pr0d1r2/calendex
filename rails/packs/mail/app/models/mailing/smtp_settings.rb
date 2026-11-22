# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Mailing
  # Action Mailer SMTP settings from root §I SMTP_URL
  # (`smtp://[user[:password]@]host[:port]`), Mailpit by default (.:C7).
  module SmtpSettings
    module_function

    # The settings hash; credentials only when the URL names them.
    def parse(url)
      uri = ::URI.parse(url)
      { address: uri.host, port: uri.port, user_name: uri.decoded_user, password: uri.decoded_password }.compact
    end
  end
end
