# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

::RSpec.describe(::Mailing::Booking) do
  subject(:booking) do
    described_class.new(
      id: 1,
      title: 'Intro',
      start_at: ::Time.utc(2026, 3, 29, 0, 30),
      end_at: ::Time.utc(2026, 3, 29, 1),
      name: 'Ada',
      email: 'ada@example.com',
      time_zone: 'Europe/Warsaw'
    )
  end

  it 'has no booker link, no Meet link and SEQUENCE 0 unless given' do
    expect(booking.to_h.values_at(:url, :meet_url, :sequence)).to(eq([nil, nil, 0]))
  end

  it 'shows times in the booker zone across spring-forward (.:V4)' do
    expect(
      [booking.local_start, booking.local_end].map do |time|
        time.strftime('%H:%M %Z')
      end
    ).to(eq(['01:30 CET', '03:00 CEST']))
  end
end
