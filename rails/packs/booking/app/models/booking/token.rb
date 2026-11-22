# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Booking
  # The booker's token (.:V9): 256 random bits, of which the bookings table
  # keeps only the hex SHA-256. The raw token lives in the 303 Location and
  # the booker's mail. A mail job carries it sealed (encrypted and signed
  # with a key derived from CALENDEX_SECRET_KEY), never in the clear.
  module Token
    PURPOSE = 'booking/token'
    public_constant :PURPOSE

    module_function

    # A fresh raw token, urlsafe base64 of 32 random bytes.
    def generate = ::SecureRandom.urlsafe_base64(32)

    # The hex SHA-256 the table stores for a token.
    def digest(token) = ::Digest::SHA256.hexdigest(token.to_s)

    # The token sealed for a job argument.
    def seal(token) = encryptor.encrypt_and_sign(token, purpose: ::Booking::Token::PURPOSE)

    # The token of a sealed value, or nil for nil or anything forged.
    def unseal(sealed)
      sealed && encryptor.decrypt_and_verify(sealed, purpose: ::Booking::Token::PURPOSE)
    rescue ::ActiveSupport::MessageEncryptor::InvalidMessage
      nil
    end

    # The encryptor keyed from the app's secret_key_base.
    def encryptor
      key = ::Rails.application.key_generator.generate_key(::Booking::Token::PURPOSE, 32)
      ::ActiveSupport::MessageEncryptor.new(key)
    end
  end
end
