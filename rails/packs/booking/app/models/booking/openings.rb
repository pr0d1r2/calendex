# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Booking
  # The free slot starts of one event type for one booker zone (.:V3): the
  # owner's hours from availability, busy from the fake Google (asked every
  # time, .:V5) and from active bookings padded by their own buffers, the
  # range of the exclusion constraint (.:V2). A reschedule leaves its own
  # booking out (`except`).
  class Openings
    # Busy is asked this far around the dates, so any zone and buffer fits.
    MARGIN = 2.days
    public_constant :MARGIN

    attr_reader :offering, :zone

    def initialize(offering, zone, except: nil)
      @offering = offering
      @zone = zone
      @except = except
    end

    # The free starts on those local dates in the zone, UTC Times ascending,
    # Google asked: a Calendar::Error raises.
    def starts(dates) = compute(dates) { |span| ::Calendar.busy(span) }

    # The same with Google's busy times left out (.:V5, slot page only).
    def starts_without_google(dates) = compute(dates) { [] }

    # Whether that UTC start is free now (booking:V2), Google asked.
    def free?(start_at)
      date = start_at.in_time_zone(zone).to_date
      starts(date..date).include?(start_at)
    end

    private

    # Slots.compute over bookings plus the block's busy for the span.
    def compute(dates)
      span = span(dates)
      ::Slots.compute(query(dates, booked(span) + yield(span)))
    end

    def query(dates, busy)
      schedule = ::Availability.rules(offering)
      ::Slots::Query.new(offering:, schedule:, busy:, now: ::Time.current, range: dates, tz: zone)
    end

    # The UTC time range around the local dates.
    def span(dates)
      margin = ::Booking::Openings::MARGIN
      (dates.first.in_time_zone('UTC') - margin)...(dates.last.in_time_zone('UTC') + margin)
    end

    def booked(span) = ::Booking::Booking.near(span).where.not(id: @except).map(&:padded)
  end
end
