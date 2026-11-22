# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Auth
  # A magic-link token (auth §I, auth:V1, .:V9): 256 random bits mailed to
  # the owner, only their SHA-256 stored, good once within 15 minutes.
  class LoginToken < ::ApplicationRecord
    TTL = 15.minutes
    public_constant :TTL

    validates :token_sha256, presence: true, uniqueness: true, length: { is: 64 }
    validates :expires_at, presence: true

    # A new token; the caller mails it, the database keeps its digest.
    def self.issue
      token = ::SecureRandom.urlsafe_base64(32)
      create!(token_sha256: digest(token), expires_at: ::Auth::LoginToken::TTL.from_now)
      token
    end

    # True once for an issued, unexpired token. The row lock makes a
    # concurrent second redeem wait, then find the token used.
    def self.redeem(token)
      now = ::Time.current
      transaction do
        login = lock.where('expires_at > ?', now).find_by(token_sha256: digest(token), used_at: nil)
        login.present? && login.update!(used_at: now)
      end
    end

    # The hex SHA-256 stored for a token.
    def self.digest(token) = ::Digest::SHA256.hexdigest(token.to_s)
  end
end
