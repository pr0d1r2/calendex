# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Mailing
  # The owner's magic link (root §I mail, .:V9).
  class LoginMailer < ::Mailing::ApplicationMailer
    helper_method :login

    # One message to the Mailing::Login's address with its link.
    def magic_link
      mail(to: login.email)
    end

    private

    def login = params[:login]
  end
end
