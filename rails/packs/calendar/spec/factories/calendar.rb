# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# The calendar pack's records.
::FactoryBot.define do
  factory(:calendar_credential, class: '::Calendar::Credential') do
    refresh_token { '1//fake-refresh-token' }
    access_token { 'ya29.fake-access-token' }
    expires_at { 1.hour.from_now }
  end
end
