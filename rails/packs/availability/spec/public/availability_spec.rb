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
end
