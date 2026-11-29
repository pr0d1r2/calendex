# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../support/ical_reader'

::RSpec.describe(::Mailing) do
  let(:deliveries) { ::ActionMailer::Base.deliveries }

  before { deliveries.clear }

  describe '.deliver' do
    it 'sends the magic link to the login address' do
      described_class.deliver(:magic_link, build(:mailing_login))
      expect(deliveries.map(&:to)).to(eq([['owner@example.com']]))
    end

    described_class::BOOKING_KINDS.each do |kind|
      it "sends #{kind} to the booker and the owner, one message each" do
        described_class.deliver(kind, build(:mailing_booking))
        expect(deliveries.map(&:to)).to(eq([['ada@example.com'], ['owner@example.com']]))
      end
    end

    it 'sends only to the recipients named, in order (.:V6: a retry resends none)' do
      described_class.deliver(:confirmation, build(:mailing_booking), to: %i[owner])
      expect(deliveries.map(&:to)).to(eq([['owner@example.com']]))
    end

    it 'refuses an unknown kind' do
      expect { described_class.deliver(:invoice, build(:mailing_booking)) }
        .to(raise_error(::ArgumentError, /invoice/))
    end
  end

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
