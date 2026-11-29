# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../support/booking'

# The booking pack's public API (booking §I).
::RSpec.describe(::Booking) do
  let(:offering) { ::BookingSpec.seed                                 }
  let(:booking)  { ::BookingSpec.book(offering, ::BookingSpec::FIRST) }

  describe '.find' do
    it 'answers a Booking::Summary' do
      expect(described_class.find(booking.id)).to(eq(::Booking::Summary.from(booking)))
    end

    it 'answers nil for no booking' do
      expect(described_class.find(0)).to(be_nil)
    end
  end

  describe '.mail' do
    it 'answers the mail value without the token link (.:V9)' do
      expect(described_class.mail(booking.id)).to(have_attributes(title: 'Intro call', url: nil))
    end

    it 'answers nil for no booking' do
      expect(described_class.mail(0)).to(be_nil)
    end
  end

  describe '.upcoming' do
    it 'lists active bookings starting in the range, by start' do
      later = ::BookingSpec.book(offering, 2.hours.after(::BookingSpec::FIRST))
      ::BookingSpec.book(offering, 1.hour.after(::BookingSpec::FIRST), cancelled_at: ::Time.current)
      range = booking.start_at..later.start_at
      expect(described_class.upcoming(range).map(&:id)).to(eq([booking.id, later.id]))
    end
  end

  describe '.announce' do
    it 'instruments the event with the booking id, SEQUENCE and start (.:V8)' do
      payloads = []
      callback = ->(*, payload) { payloads << payload }
      ::ActiveSupport::Notifications.subscribed(callback, 'booked.booking') { described_class.announce(:booked, booking) }
      expect(payloads).to(eq([{ id: booking.id, sequence: booking.sequence, start_at: booking.start_at }]))
    end
  end
end
