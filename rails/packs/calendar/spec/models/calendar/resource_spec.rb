# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../../support/google'

# The Google Calendar JSON the client sends and reads.
::RSpec.describe(::Calendar::Resource) do
  describe '.free_busy' do
    it 'asks for the range in UTC, primary calendar only' do
      range = ::Time.utc(2026, 1, 5).in_time_zone('Europe/Warsaw')...::Time.utc(2026, 1, 12)
      expect(described_class.free_busy(range))
        .to(eq(timeMin: '2026-01-05T00:00:00Z', timeMax: '2026-01-12T00:00:00Z', items: [{ id: 'primary' }]))
    end
  end

  describe '.busy' do
    let(:busy) { described_class.busy(::JSON.parse(::CalendarSpec.fixture('freebusy'))) }

    it 'reads the fixture busy list as UTC ranges, end exclusive (.:V5)' do
      expect(busy.first).to(eq(::Time.utc(2026, 1, 5, 10)...::Time.utc(2026, 1, 5, 11)))
    end

    it 'reads every interval of the fixture week' do
      expect(busy.size).to(eq(5))
    end

    it 'reads no busy when Google lists none for the calendar' do
      expect(described_class.busy(::JSON.parse('{"calendars":{}}'))).to(eq([]))
    end

    it 'raises Calendar::Error for calendars that are no object (.:V5)' do
      expect { described_class.busy(::JSON.parse('{"calendars":[]}')) }
        .to(raise_error(::Calendar::Error, 'Google answered malformed data'))
    end

    it 'raises Calendar::Error for a busy time that is not ISO 8601' do
      expect { described_class.busy(::JSON.parse('{"calendars":{"primary":{"busy":[{"start":"x","end":"y"}]}}}')) }
        .to(raise_error(::Calendar::Error, 'Google answered malformed data'))
    end
  end

  describe '.event' do
    it 'sets summary, UTC start and end, and the booker as attendee (.:V7)' do
      expect(described_class.event(::CalendarSpec.invite)).to(eq(::CalendarSpec.insert_body.except(:conferenceData)))
    end
  end

  describe '.with_meet' do
    it 'adds a Meet request keyed by the booking id (.:V6)' do
      expect(described_class.with_meet(::CalendarSpec.invite)).to(eq(::CalendarSpec.insert_body))
    end
  end
end
