# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# The seed the HTTP contract suite assumes (bench/contract/README.md, root
# V1): event type intro-30, 30 minutes, no buffers, no notice, 60 days
# ahead, and weekly hours Monday to Friday 09:00-17:00 in the owner's zone
# (CALENDEX_TIME_ZONE=Europe/Warsaw). Idempotent: run it again and nothing
# changes; other rows are left alone. Never in test (booking.yml
# contract_seed): `parallel:setup` seeds every worker database.
return unless ::Rails.configuration.x.booking.contract_seed

::Availability::EventType.find_or_create_by!(slug: 'intro-30') do |event_type|
  event_type.name = 'Intro call'
  event_type.duration_min = 30
end

(1..5).each do |weekday|
  ::Availability::AvailabilityRule.find_or_create_by!(weekday:, start_time: '09:00', end_time: '17:00')
end
