# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../../support/booking'

# Free slots from availability, bookings and the fake Google (.:V3, .:V5,
# booking:V2).
::RSpec.describe(::Booking::Openings) do
  include ::ActiveSupport::Testing::TimeHelpers

  let(:offering) { ::BookingSpec.seed                       }
  let(:monday)   { ::BookingSpec::WEEK..::BookingSpec::WEEK }
  let(:first)    { ::BookingSpec::FIRST                     }

  before { travel_to(::BookingSpec::NOW) }

  # The free starts of the dates in monday for that zone.
  def starts(except: nil, zone: 'Europe/Warsaw') = described_class.new(offering, zone, except:).starts(monday)

  it 'offers the owner hours on the duration grid' do
    expect([starts.size, starts.first, starts.last]).to(eq([16, first, first + 450.minutes]))
  end

  it 'leaves out an active booking padded by its own buffers (.:V2)' do
    ::BookingSpec.book(offering, first, buffer_after: 30.minutes)
    expect(starts.first(2)).to(eq([first + 60.minutes, first + 90.minutes]))
  end

  it 'offers the slot of a cancelled booking' do
    ::BookingSpec.book(offering, first, cancelled_at: ::Time.current)
    expect(starts.first).to(eq(first))
  end

  it 'offers the slot of the booking it leaves out (reschedule)' do
    booking = ::BookingSpec.book(offering, first)
    expect(starts(except: booking.id).first).to(eq(first))
  end

  it 'groups the dates in the booker zone' do
    expect(starts(zone: 'Asia/Tokyo').first).to(eq(::Time.utc(2026, 12, 7, 8)))
  end

  describe 'with a connected calendar (.:V5)' do
    let(:offering) { ::BookingSpec.seed }
    let(:monday) { ::Date.new(2026, 1, 5)..::Date.new(2026, 1, 5) }

    before do
      travel_to(::Time.utc(2026, 1, 1))
      create(:calendar_credential)
    end

    it 'leaves out the fake Google busy times' do
      stub_request(:post, ::BookingSpec::BUSY_URL).to_return(::BookingSpec.google('freebusy'))
      expect(starts.to_set(&:hour).to_a).to(eq([8, 9, 11, 12, 13, 14, 15]))
    end

    it 'asks Google every time, uncached' do
      stub = stub_request(:post, ::BookingSpec::BUSY_URL).to_return(::BookingSpec.google('freebusy'))
      2.times { starts }
      expect(stub).to(have_been_requested.twice)
    end

    it 'raises Calendar::Error when Google fails' do
      stub_request(:post, ::BookingSpec::BUSY_URL).to_return(::BookingSpec.google('error-500', status: 500))
      expect { starts }
        .to(raise_error(::Calendar::Error))
    end

    it 'asks Google nothing without Google' do
      described_class.new(offering, 'UTC').starts_without_google(monday)
      expect(a_request(:post, ::BookingSpec::BUSY_URL)).not_to(have_been_made)
    end
  end

  describe '#free?' do
    let(:openings) { described_class.new(offering, 'Europe/Warsaw') }

    it 'is true for a free slot start' do
      expect(openings.free?(first)).to(be(true))
    end

    it 'is false off the grid' do
      expect(openings.free?(first + 10.minutes)).to(be(false))
    end

    it 'is false for a booked slot (booking:V2)' do
      ::BookingSpec.book(offering, first)
      expect(openings.free?(first)).to(be(false))
    end
  end
end
