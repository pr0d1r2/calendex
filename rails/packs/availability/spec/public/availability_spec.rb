# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

# The availability pack's public API (availability §I).
::RSpec.describe(::Availability) do
  describe '.time_zone (.:V4)' do
    it 'is CALENDEX_TIME_ZONE, Europe/Warsaw by default' do
      expect(described_class.time_zone).to(eq('Europe/Warsaw'))
    end
  end

  describe '.event_types' do
    it 'lists the active ones as offerings, by name' do
      create(:availability_event_type, name: 'Zoom chat', slug: 'zoom')
      create(:availability_event_type, name: 'Intro', slug: 'intro-30')
      create(:availability_event_type, active: false)
      expect(described_class.event_types.map(&:slug)).to(eq(%w[intro-30 zoom]))
    end

    it 'hands out values, not records' do
      create(:availability_event_type)
      expect(described_class.event_types).to(all(be_a(::Availability::Offering)))
    end
  end

  describe '.event_type' do
    it 'finds an active one by slug' do
      create(:availability_event_type, slug: 'intro-30')
      expect(described_class.event_type('intro-30').slug).to(eq('intro-30'))
    end

    it 'is nil for an inactive one' do
      create(:availability_event_type, slug: 'intro-30', active: false)
      expect(described_class.event_type('intro-30')).to(be_nil)
    end

    it 'is nil for an unknown slug' do
      expect(described_class.event_type(nil)).to(be_nil)
    end
  end

  describe '.event_type_by_id' do
    it 'finds one by id, inactive too' do
      event_type = create(:availability_event_type, active: false)
      expect(described_class.event_type_by_id(event_type.id).id).to(eq(event_type.id))
    end

    it 'is nil for an unknown id' do
      expect(described_class.event_type_by_id(0)).to(be_nil)
    end
  end

  describe '.rules (availability §I, .:V3, .:V4)' do
    include ::ActiveSupport::Testing::TimeHelpers

    # 23:30 UTC on 30 Nov 2026 is already 1 Dec in Warsaw.
    before { travel_to(::Time.utc(2026, 11, 30, 23, 30)) }

    let(:offering) { create(:availability_event_type, horizon_days: 7).to_offering }
    let(:schedule) { described_class.rules(offering)                               }

    # An override of that kind on that date, 10:00 to 11:00.
    def override_on(date, kind = 'remove')
      create(:availability_date_override, date:, kind:, start_time: '10:00', end_time: '11:00')
    end

    it 'names the owner zone' do
      expect(schedule.time_zone).to(eq('Europe/Warsaw'))
    end

    it 'hands out every weekly range, by weekday then start' do
      create(:availability_rule, weekday: 2, start_time: '09:00', end_time: '12:00')
      create(:availability_rule, weekday: 1, start_time: '13:00', end_time: '17:00')
      expect(schedule.weekly.map(&:weekday)).to(eq([1, 2]))
    end

    it 'hands out the overrides from today to today + horizon, in the owner zone' do
      %w[2026-11-30 2026-12-01 2026-12-08 2026-12-09].each { |date| override_on(date) }
      expect(schedule.overrides.map(&:date)).to(eq([::Date.new(2026, 12, 1), ::Date.new(2026, 12, 8)]))
    end

    it 'hands out both kinds as values' do
      override_on('2026-12-02', 'add')
      expect(schedule.overrides.sole.to_h.values).to(eq([::Date.new(2026, 12, 2), '10:00', '11:00', :add]))
    end
  end
end
