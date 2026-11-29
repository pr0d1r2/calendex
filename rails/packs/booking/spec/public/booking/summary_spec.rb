# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../../support/booking'

# A booking as the other packs see it (booking §I).
::RSpec.describe(::Booking::Summary) do
  let(:booking) { ::BookingSpec.book(::BookingSpec.offering(id: 9), ::BookingSpec::FIRST) }

  it 'carries the record fields' do
    fields = { id: booking.id, event_type_id: 9, start_at: ::BookingSpec::FIRST, tz: 'Europe/Warsaw' }
    expect(described_class.from(booking).to_h).to(include(fields))
  end

  it 'is active until cancelled' do
    expect(described_class.from(booking)).to(be_active)
  end

  it 'is not active once cancelled' do
    booking.cancel('token')
    expect(described_class.from(booking)).not_to(be_active)
  end
end
