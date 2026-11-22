# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Mailing
  # Base of the pack's mailers: SMTP to SMTP_URL (.:C7), from the owner.
  # The delivery method stays the environment's (:test in specs).
  class ApplicationMailer < ::ActionMailer::Base
    self.smtp_settings = ::Mailing::SmtpSettings.parse(::Rails.configuration.x.mailing.smtp_url)
    default(from: -> { ::Mailing.owner_email })
  end
end
