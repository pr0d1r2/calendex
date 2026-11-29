# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Calendar
  # The owner's Google tokens (calendar §I, .:V10): at most one row, there
  # while the calendar is connected. The refresh token is encrypted at rest
  # by Active Record Encryption; the short-lived access token is not.
  class Credential < ::ApplicationRecord
    encrypts :refresh_token

    validates :refresh_token, :access_token, :expires_at, presence: true

    # The connected credential, or nil.
    def self.current = take

    # Replaces any credential with the tokens of a code exchange (a Google
    # token response: access_token, expires_in, refresh_token). A malformed
    # one is a Calendar::Error and stores nothing.
    def self.store!(token)
      ::Calendar::Error.wrapping { transaction { replace!(token) } }
    end

    # Inside store!'s transaction: the one row, of that token.
    def self.replace!(token)
      delete_all
      create!(refresh_token: token['refresh_token'], **access(token))
    end

    # The access-token columns of a Google token response.
    def self.access(token)
      { access_token: token['access_token'], expires_at: Integer(token['expires_in']).seconds.from_now }
    end

    # Takes a refresh response: a new access token, and the refresh token
    # when Google sends one (real Google usually does not, fixtures README).
    # A malformed one is a Calendar::Error.
    def renew(token)
      ::Calendar::Error.wrapping do
        update!(**self.class.access(token), refresh_token: token['refresh_token'] || refresh_token)
      end
    end
  end
end
