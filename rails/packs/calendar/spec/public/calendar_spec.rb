# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../support/google'

# The calendar pack's public API (calendar §I fn).
::RSpec.describe(::Calendar) do
  let(:week)   { ::Time.utc(2026, 1, 5)...::Time.utc(2026, 1, 12) }
  let(:invite) { ::CalendarSpec.invite                            }

  # The API URL of a path.
  def api_url(path) = "#{::CalendarSpec::BASE}/calendar/v3#{path}"

  it 'names its tables calendar_*' do
    expect(::Calendar::Credential.table_name).to(eq('calendar_credentials'))
  end

  context 'without a connected calendar' do
    it 'is not connected' do
      expect(described_class.connected?).to(be(false))
    end

    it 'has no busy intervals and asks Google nothing' do
      expect(described_class.busy(week)).to(eq([]))
    end

    it 'inserts, updates and deletes nothing' do
      answers = [described_class.insert_event(invite), described_class.update_event('e', invite)]
      expect(answers << described_class.delete_event('e')).to(eq([nil, nil, nil]))
    end
  end

  context 'with a connected calendar' do
    before { create(:calendar_credential) }

    it 'is connected' do
      expect(described_class.connected?).to(be(true))
    end

    it 'fetches busy from Google on every call, uncached (.:V5)' do
      call = stub_request(:post, api_url('/freeBusy')).to_return(::CalendarSpec.reply('freebusy'))
      2.times { described_class.busy(week) }
      expect(call).to(have_been_requested.twice)
    end

    it 'inserts an event with its Meet link (.:V6)' do
      stub_request(:post, api_url('/calendars/primary/events?conferenceDataVersion=1'))
        .to_return(::CalendarSpec.reply('event'))
      expect(described_class.insert_event(invite)).to(eq(::CalendarSpec.event))
    end

    it 'updates an event (.:V7)' do
      stub_request(:patch, api_url('/calendars/primary/events/e')).to_return(::CalendarSpec.reply('event'))
      expect(described_class.update_event('e', invite)).to(eq(::CalendarSpec.event))
    end

    it 'deletes an event (.:V7)' do
      call = stub_request(:delete, api_url('/calendars/primary/events/e')).to_return(status: 204)
      described_class.delete_event('e')
      expect(call).to(have_been_requested)
    end

    it 'raises Calendar::Error when Google times out (.:V5)' do
      stub_request(:post, api_url('/freeBusy')).to_timeout
      expect { described_class.busy(week) }
        .to(raise_error(::Calendar::Error))
    end
  end
end
