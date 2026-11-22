# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Auth
  # Mails a magic link when the address is the owner's (auth:V1, .:V9).
  # POST /login enqueues this for every address, so the request does the
  # same work, and answers alike, whoever asks; the raw token exists only
  # inside this job and the mail, never in the queue table.
  class MagicLinkJob < ::ApplicationJob
    queue_as :auth_magic_link

    # Issues a token and mails its link to the owner; nothing otherwise.
    def perform(email)
      return unless owner?(email)

      url = "#{::Rails.configuration.x.auth.base_url}/login/#{::Auth::LoginToken.issue}"
      ::Mailing.deliver(:magic_link, ::Mailing::Login.new(email: ::Mailing.owner_email, url:))
    end

    private

    def owner?(email) = email.to_s.strip.casecmp?(::Mailing.owner_email)
  end
end
