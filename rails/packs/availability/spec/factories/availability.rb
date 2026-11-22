# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# The availability pack's records.
::FactoryBot.define do
  factory(:availability_event_type, class: '::Availability::EventType') do
    sequence(:slug) { |n| "event-type-#{n}" }
    name { 'Intro call' }
    duration_min { 30 }
  end
end
