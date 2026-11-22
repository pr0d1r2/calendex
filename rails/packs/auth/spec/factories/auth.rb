# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# The auth pack's records.
::FactoryBot.define do
  factory(:auth_login_token, class: '::Auth::LoginToken') do
    sequence(:token_sha256) { |n| ::Digest::SHA256.hexdigest("token-#{n}") }
    expires_at { 15.minutes.from_now }
  end
end
