# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../../support/booking'

# A booking as calendar and mail take it.
::RSpec.describe(::Booking::Views) do
  let(:offering) { ::BookingSpec.seed                                                                                  }
  let(:booking)  { ::BookingSpec.book(offering, ::BookingSpec::FIRST, meet_url: 'https://meet.example/x', sequence: 2) }

  describe '.invite' do
    it 'carries the booking id, title, UTC times and booker' do
      times = { start_at: ::BookingSpec::FIRST, end_at: 30.minutes.after(::BookingSpec::FIRST) }
      invite = ::Calendar::Invite.new(id: booking.id, summary: 'Intro call', **times, email: 'booker@example.com')
      expect(described_class.invite(booking)).to(eq(invite))
    end
  end

  describe '.mail' do
    it 'carries the zone, Meet link and sequence' do
      fields = { time_zone: 'Europe/Warsaw', meet_url: 'https://meet.example/x', sequence: 2, url: nil }
      expect(described_class.mail(booking).to_h).to(include(fields))
    end

    it 'links the /b/:token page on the local server when the token is at hand' do
      expect(described_class.mail(booking, 'tok').url).to(eq('http://localhost:3101/b/tok'))
    end
  end

  describe '.title' do
    it 'is the event type name' do
      expect(described_class.title(booking)).to(eq('Intro call'))
    end

    it 'falls back when the event type is gone' do
      expect(described_class.title(build(:booking, event_type_id: 0))).to(eq('Meeting'))
    end
  end
end
