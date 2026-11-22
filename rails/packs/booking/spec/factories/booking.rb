# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# The booking pack's records. `token` is the raw token whose digest the row
# keeps (.:V9).
::FactoryBot.define do
  factory(:booking, class: '::Booking::Booking') do
    transient do
      token { ::SecureRandom.urlsafe_base64(32) }
    end

    sequence(:event_type_id)
    start_at { ::Time.utc(2026, 12, 7, 9) }
    end_at { start_at + 30.minutes }
    buffer_before { 0.minutes }
    buffer_after { 0.minutes }
    name { 'Ada Booker' }
    email { 'booker@example.com' }
    tz { 'Europe/Warsaw' }
    token_sha256 { ::Digest::SHA256.hexdigest(token) }
  end
end
