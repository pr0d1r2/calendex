# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Slots
  # One Slots.compute run (.:V3, .:V4). Candidates sit on a wall-clock grid
  # in the owner's zone (Slots::Hours#candidates); each becomes UTC
  # (Slots::Hours#instant), then min notice and busy are checked in UTC.
  class Computation
    # Owner dates looked at either side of the booker's range: zone offsets
    # differ by at most 26 hours.
    SPAN = 2
    public_constant :SPAN

    def initialize(query)
      @query = query
      @offering = query.offering
      @hours = ::Slots::Hours.new(query.schedule)
      @booker = ::TZInfo::Timezone.get(query.tz)
    end

    # The free slot starts: UTC Times, ascending, on the booker's dates.
    def starts
      slots = dates.flat_map { |date| day(date) }
      slots.select { |start| asked?(start) }
    end

    private

    # Owner dates from today to today + horizon (.:V3), near the range.
    def dates
      range = @query.range
      today = @hours.today(@query.now)
      span = ::Slots::Computation::SPAN
      [range.first - span, today].max..[range.last + span, today + @offering.horizon_days].min
    end

    def day(date)
      times = @hours.candidates(date, @offering.duration_min).filter_map { |minute| @hours.instant(date, minute) }
      times.select { |start| free?(start) }
    end

    # Whether the start falls on a date of the range in the booker's zone.
    def asked?(start) = @query.range.cover?(@booker.to_local(start).to_date)

    def free?(start) = start >= earliest && @query.busy.none? { |busy| padded(start).overlap?(busy) }

    def earliest = @query.now + @offering.min_notice_min.minutes

    # The slot with its buffers, end exclusive.
    def padded(start)
      length = @offering.duration_min + @offering.buffer_after_min
      (start - @offering.buffer_before_min.minutes)...(start + length.minutes)
    end
  end
end
