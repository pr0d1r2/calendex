# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# The availability pack's records.
::FactoryBot.define do
  factory(:availability_event_type, class: '::Availability::EventType') do
    sequence(:slug) { |n| "event-type-#{n}" }
    name { 'Intro call' }
    duration_min { 30 }
  end

  factory(:availability_rule, class: '::Availability::AvailabilityRule') do
    weekday { 1 }
    start_time { '09:00' }
    end_time { '17:00' }
  end

  factory(:availability_date_override, class: '::Availability::DateOverride') do
    date { ::Date.new(2026, 12, 24) }
    start_time { '09:00' }
    end_time { '17:00' }
    kind { 'remove' }
  end
end
