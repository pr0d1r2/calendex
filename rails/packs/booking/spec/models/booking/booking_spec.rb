# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../../support/booking'

# The bookings table (booking §I) and its exclusion constraint (.:V2).
::RSpec.describe(::Booking::Booking) do
  include ::ActiveSupport::Testing::TimeHelpers

  let(:offering) { ::BookingSpec.offering    }
  let(:start)    { ::BookingSpec::FIRST      }

  describe 'validations' do
    subject(:booking) { build(:booking) }

    it { is_expected.to(validate_presence_of(:name)) }
    it { is_expected.to(validate_presence_of(:email)) }
    it { is_expected.to(validate_presence_of(:tz)) }
    it { is_expected.to(validate_presence_of(:start_at)) }
    it { is_expected.to(validate_presence_of(:end_at)) }
    it { is_expected.to(validate_presence_of(:event_type_id)) }
    it { is_expected.to(validate_presence_of(:buffer_before)) }
    it { is_expected.to(validate_presence_of(:buffer_after)) }
    it { is_expected.to(validate_length_of(:token_sha256).is_equal_to(64)) }
    it { is_expected.to(validate_uniqueness_of(:token_sha256)) }
    it { is_expected.to(validate_numericality_of(:sequence).only_integer.is_greater_than_or_equal_to(0)) }

    it 'refuses nil answers' do
      booking.answers = nil
      expect(booking).not_to(be_valid)
    end
  end

  describe '.book!' do
    let(:form) { ::Booking::Request.new(start_at: start.iso8601, tz: 'UTC', name: ' Ada ', email: 'ada@example.com ') }
    let(:placed) { described_class.book!(offering, form) }

    it 'stores the slot with the event type length and buffers' do
      booking = described_class.book!(::BookingSpec.offering(buffer_before_min: 10, buffer_after_min: 5), form).first
      expect(booking.slice(:start_at, :end_at, :buffer_before, :buffer_after).values)
        .to(eq([start, start + 30.minutes, 10.minutes, 5.minutes]))
    end

    it 'stores the booker fields, trimmed' do
      expect(placed.first.slice(:name, :email, :tz).values).to(eq(%w[Ada ada@example.com UTC]))
    end

    it 'keeps only the SHA-256 of the raw token it answers (.:V9)' do
      booking, token = placed
      expect(booking.reload.token_sha256).to(eq(::Digest::SHA256.hexdigest(token)))
    end

    it 'is found by its raw token' do
      booking, token = placed
      expect(described_class.with_token(token)).to(eq(booking))
    end
  end

  describe 'the exclusion constraint (.:V2)' do
    before { ::BookingSpec.book(offering, start, buffer_after: 15.minutes) }

    it 'refuses an overlapping active booking' do
      expect { ::BookingSpec.book(offering, start + 10.minutes) }
        .to(raise_error(::ActiveRecord::ExclusionViolation))
    end

    it 'counts the buffers' do
      expect { ::BookingSpec.book(offering, start + 40.minutes) }
        .to(raise_error(::ActiveRecord::ExclusionViolation))
    end

    it 'lets a touching booking in' do
      expect { ::BookingSpec.book(offering, start + 45.minutes) }
        .to(change(described_class, :count).by(1))
    end

    it 'ignores cancelled bookings' do
      described_class.sole.cancel
      expect { ::BookingSpec.book(offering, start) }
        .to(change(described_class, :count).by(1))
    end
  end

  describe '.near' do
    it 'finds active bookings around the range' do
      booking = ::BookingSpec.book(offering, start)
      ::BookingSpec.book(offering, start + 1.hour, cancelled_at: ::Time.current)
      ::BookingSpec.book(offering, start + 3.days)
      expect(described_class.near(start...(start + 1.hour))).to(eq([booking]))
    end
  end

  describe '#padded' do
    it 'is the range the constraint guards' do
      booking = ::BookingSpec.book(offering, start, buffer_before: 5.minutes, buffer_after: 10.minutes)
      expect(booking.padded).to(eq((start - 5.minutes)...(start + 40.minutes)))
    end
  end

  describe '#started?' do
    let(:booking) { ::BookingSpec.book(offering, start) }

    it 'is false before the start' do
      expect(booking.started?(start - 1.second)).to(be(false))
    end

    it 'is true from the start on (booking:V4)' do
      expect(booking.started?(start)).to(be(true))
    end
  end

  describe '#cancel' do
    let(:booking) { ::BookingSpec.book(offering, start) }

    before { travel_to(::BookingSpec::NOW) }

    it 'cancels once, true' do
      expect([booking.cancel, booking.cancelled_at]).to(eq([true, ::BookingSpec::NOW]))
    end

    it 'answers false the second time' do
      booking.cancel
      expect(booking.cancel).to(be(false))
    end

    it 'keeps the first cancel time' do
      booking.cancel
      travel(1.hour)
      booking.cancel
      expect(booking.reload.cancelled_at).to(eq(::BookingSpec::NOW))
    end
  end

  describe '#move_to' do
    let(:booking) { ::BookingSpec.book(offering, start) }

    it 'keeps the length and adds one to the sequence (.:V7)' do
      booking.move_to(start + 2.hours)
      expect(booking.reload.slice(:start_at, :end_at, :sequence).values).to(eq([start + 2.hours, start + 2.5.hours, 1]))
    end

    it 'refuses a taken slot' do
      ::BookingSpec.book(offering, start + 2.hours)
      expect { booking.move_to(start + 2.hours) }
        .to(raise_error(::ActiveRecord::ExclusionViolation))
    end
  end
end
