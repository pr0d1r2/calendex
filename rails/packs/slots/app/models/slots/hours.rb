# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Slots
  # The owner's hours from an Availability::Schedule (.:V3) as minutes of
  # the local day in the owner's zone. Wall-clock arithmetic stays here;
  # only #instant turns a wall-clock time into UTC (.:V4).
  class Hours
    def initialize(schedule)
      @zone = ::TZInfo::Timezone.get(schedule.time_zone)
      @weekly = schedule.weekly.group_by(&:weekday)
      @overrides = schedule.overrides.group_by { |override| [override.date, override.kind] }
    end

    # The owner's local date at the Time.
    def today(now) = @zone.to_local(now).to_date

    # The wall-clock slot starts of the date, in minutes: on the grid of
    # each open Span, minus every one a removed override overlaps.
    def candidates(date, length)
      closed = removed(date)
      grid = spans(date).flat_map { |span| span.grid(length) }
      grid.reject { |minute| overlap?(closed, minute, minute + length) }
    end

    # The open Spans of the date, ascending: its weekday's ranges and its
    # added overrides, overlapping or touching ones merged into one.
    def spans(date)
      spans = [*@weekly.fetch(date.wday, []), *overrides(date, :add)].map { |range| ::Slots::Span.of(range) }
      spans.sort_by(&:from).reduce([]) { |acc, elem| join(acc, elem) }
    end

    # The UTC Time of the wall-clock minute on the date: nil when the zone
    # skips it (spring-forward), the first occurrence, the larger offset,
    # when it repeats (fall-back).
    def instant(date, minute)
      wall = date.to_time(:utc) + minute.minutes
      offset = @zone.periods_for_local(wall).map(&:observed_utc_offset).max
      wall - offset if offset
    end

    private

    def overrides(date, kind) = @overrides.fetch([date, kind], [])

    def removed(date) = overrides(date, :remove).map { |override| ::Slots::Span.of(override) }

    def overlap?(spans, from, to) = spans.any? { |span| span.overlaps?(from, to) }

    def join(merged, span)
      last = merged.last
      last&.reaches?(span) ? [*merged[...-1], last.join(span)] : [*merged, span]
    end
  end
end
