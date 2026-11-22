# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../support/ical_reader'

::RSpec.describe(::Mailing) do
  describe '.owner_email' do
    it 'is CALENDEX_OWNER_EMAIL, read at boot (contract default)' do
      expect(described_class.owner_email).to(eq('owner@example.com'))
    end
  end

  describe '.ics' do
    it 'builds the RFC 5545 text for a booking (mail:V1)' do
      text = described_class.ics(build(:mailing_booking, sequence: 5), method: 'CANCEL', sequence: 6)
      event = ::MailingSpec::IcalReader.parse(text).component('VEVENT')
      expect([event['UID'], event['SEQUENCE']]).to(eq(%w[42 6]))
    end
  end
end
