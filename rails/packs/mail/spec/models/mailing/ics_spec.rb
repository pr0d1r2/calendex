# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../../support/ical_reader'

::RSpec.describe(::Mailing::Ics) do
  include ::ActiveSupport::Testing::TimeHelpers

  subject(:event) { calendar.component('VEVENT') }

  let(:booking)  { build(:mailing_booking)                                           }
  let(:text)     { described_class.new(booking, method: 'REQUEST', sequence: 0).to_s }
  let(:calendar) { ::MailingSpec::IcalReader.parse(text)                             }

  before { travel_to(::Time.utc(2026, 12, 1, 8, 15, 30)) }

  it 'parses as one VCALENDAR of version 2.0 with a product id (mail:V1)' do
    expect([calendar.name, calendar['VERSION'], calendar['PRODID']]).to(eq(%w[VCALENDAR 2.0 -//calendex//calendex//EN]))
  end

  it 'requests the event (.:V7)' do
    expect(calendar['METHOD']).to(eq('REQUEST'))
  end

  it 'uses the booking id as UID (.:V7)' do
    expect(event['UID']).to(eq('42'))
  end

  it 'carries the given SEQUENCE (.:V7)' do
    event = ::MailingSpec::IcalReader.parse(described_class.new(booking, method: 'REQUEST', sequence: 3).to_s)
    expect(event.component('VEVENT')['SEQUENCE']).to(eq('3'))
  end

  it 'stamps start, end and creation in UTC (.:V4)' do
    stamps = %w[DTSTART DTEND DTSTAMP].map { |name| event[name] }
    expect(stamps).to(eq(%w[20261207T090000Z 20261207T093000Z 20261201T081530Z]))
  end

  it 'names the owner as ORGANIZER (.:V7)' do
    expect(event['ORGANIZER']).to(eq('mailto:owner@example.com'))
  end

  it 'invites the booker by name and address' do
    attendee = event.property('ATTENDEE')
    expect([attendee.value, attendee.params['CN']]).to(eq(['mailto:ada@example.com', 'Ada Lovelace']))
  end

  it 'confirms a requested event' do
    expect(event['STATUS']).to(eq('CONFIRMED'))
  end

  it 'gives the Meet link as LOCATION' do
    expect(event.text('LOCATION')).to(eq('https://meet.google.com/abc-defg-hij'))
  end

  context 'without a Meet link (.:V6)' do
    let(:booking) { build(:mailing_booking, meet_url: nil) }

    it 'has no LOCATION' do
      expect(event.properties).not_to(have_key('LOCATION'))
    end
  end

  context 'when cancelling (.:V7)' do
    let(:text) { described_class.new(booking, method: 'CANCEL', sequence: 2).to_s }

    it 'sends METHOD:CANCEL for the same UID' do
      expect([calendar['METHOD'], event['UID'], event['SEQUENCE']]).to(eq(%w[CANCEL 42 2]))
    end

    it 'marks the event cancelled' do
      expect(event['STATUS']).to(eq('CANCELLED'))
    end
  end

  it 'refuses a method other than REQUEST or CANCEL' do
    expect { described_class.new(booking, method: 'PUBLISH', sequence: 0) }
      .to(raise_error(::ArgumentError, /PUBLISH/))
  end

  context 'with TEXT that needs escaping and folding (RFC 5545 3.1, 3.3.11)' do
    let(:title)   { "Café; planning, part 1\\2\nnext line #{'ż' * 60}"                   }
    let(:booking) { build(:mailing_booking, title:, name: "Ada \"Countess\"; L, \u0007") }

    it 'reads the SUMMARY back unchanged' do
      expect(event.text('SUMMARY')).to(eq(title))
    end

    it 'folds lines over 75 octets without splitting a character' do
      expect(text.split("\r\n").map(&:bytesize).max).to(be <= 75)
    end

    it 'quotes the attendee name and drops what a parameter cannot hold' do
      expect(event.property('ATTENDEE').params['CN']).to(eq('Ada Countess; L, '))
    end
  end
end
