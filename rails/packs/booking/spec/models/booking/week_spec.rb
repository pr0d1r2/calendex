# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../../support/booking'

# One slot page: 7 dates from `week` in `tz` (root §I, .:V5).
::RSpec.describe(::Booking::Week) do
  include ::ActiveSupport::Testing::TimeHelpers

  let(:offering) { ::BookingSpec.seed  }
  let(:week)     { ::BookingSpec::WEEK }

  before { travel_to(::BookingSpec::NOW) }

  # The week from the spec Monday in that zone.
  def build(zone = 'Europe/Warsaw')
    described_class.build(::Booking::Openings.new(offering, zone), week)
  end

  describe '.build' do
    it 'holds the starts of the 7 dates, Google up' do
      page = build
      expect([page.starts.size, page.google_down]).to(eq([80, false]))
    end

    context 'when the fake Google fails (.:V5)' do
      before do
        create(:calendar_credential)
        stub_request(:post, ::BookingSpec::BUSY_URL).to_return(::BookingSpec.google('error-500', status: 500))
      end

      it 'keeps the slots without Google busy and says so' do
        page = build
        expect([page.starts.size, page.google_down]).to(eq([80, true]))
      end
    end
  end

  describe '.first' do
    it 'reads a YYYY-MM-DD week' do
      expect(described_class.first('2026-12-07', 'UTC')).to(eq(week))
    end

    it 'falls back to today in the zone' do
      expect(described_class.first('soon', 'Pacific/Kiritimati')).to(eq(::Date.new(2026, 11, 30)))
    end

    it 'falls back for no week' do
      expect(described_class.first(nil, 'Pacific/Pago_Pago')).to(eq(::Date.new(2026, 11, 29)))
    end
  end

  describe '#days' do
    it 'lists every date, empty ones too, with local starts' do
      days = build('Asia/Tokyo').days
      expect([days.size, days.first.first, days.first.last.first.hour, days[6].last]).to(eq([7, week, 17, []]))
    end
  end

  it 'knows the weeks around it' do
    page = build
    expect([page.previous, page.following]).to(eq([week - 7, week + 7]))
  end
end
