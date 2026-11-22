# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../../support/cases'

# One Slots.compute run (.:V3); the shared cases cover the rules, these the
# shape of the inputs it accepts.
::RSpec.describe(::Slots::Computation) do
  let(:monday)   { ::Date.new(2026, 1, 5)                                                             }
  let(:weekly)   { [::Availability::Weekly.new(weekday: 1, start_time: '09:00', end_time: '10:00')]   }
  let(:schedule) { ::Availability::Schedule.new(time_zone: 'Europe/Warsaw', weekly:, overrides: [])   }
  let(:minutes)  { { duration_min: 30, buffer_before_min: 0, buffer_after_min: 0, min_notice_min: 0 } }
  let(:query) do
    ::Slots::Query.new(
      offering: ::SlotsSpec.offering(**minutes, horizon_days: 60),
      schedule:,
      busy: [],
      now: ::Time.zone.parse('2026-01-01 00:00'),
      range: monday..monday,
      tz: 'Europe/Warsaw'
    )
  end

  it 'answers ascending UTC starts' do
    expect(described_class.new(query).starts).to(eq([::Time.utc(2026, 1, 5, 8), ::Time.utc(2026, 1, 5, 8, 30)]))
  end

  it 'accepts busy ranges of ActiveSupport times' do
    busy = [::Time.zone.parse('2026-01-05 08:00')...::Time.zone.parse('2026-01-05 08:30')]
    expect(described_class.new(query.with(busy:)).starts).to(eq([::Time.utc(2026, 1, 5, 8, 30)]))
  end

  it 'answers nothing for a range past the horizon' do
    expect(described_class.new(query.with(range: (monday + 70)..(monday + 76))).starts).to(eq([]))
  end
end
