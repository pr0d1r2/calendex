# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# The mail pack's public value objects, as its callers build them.
::FactoryBot.define do
  factory(:mailing_booking, class: '::Mailing::Booking') do
    id { 42 }
    title { 'Intro call' }
    start_at { ::Time.utc(2026, 12, 7, 9) }
    end_at { ::Time.utc(2026, 12, 7, 9, 30) }
    name { 'Ada Lovelace' }
    email { 'ada@example.com' }
    time_zone { 'Europe/Warsaw' }
    url { 'http://localhost:3101/b/abc123' }
    meet_url { 'https://meet.google.com/abc-defg-hij' }
    # `sequence` is FactoryBot's own word, so the attribute is added by name.
    add_attribute(:sequence) { 0 }

    initialize_with { new(**attributes) }
  end

  factory(:mailing_login, class: '::Mailing::Login') do
    email { 'owner@example.com' }
    url { 'http://localhost:3101/login/t0k3n' }

    initialize_with { new(**attributes) }
  end
end
