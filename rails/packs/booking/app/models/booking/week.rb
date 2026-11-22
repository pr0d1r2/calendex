# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Booking
  # One slot page (root §I `/:slug?week&tz`): 7 local dates from `first` in
  # `tz` and the free starts on them. When the fake Google fails the slots
  # leave its busy out and `google_down` is set, for the page notice (.:V5).
  Week =
    ::Data.define(:offering, :tz, :first, :starts, :google_down) do
      # The week of the Booking::Openings from that first date, Google asked.
      def self.build(openings, first)
        fields = { offering: openings.offering, tz: openings.zone, first: }
        dates = first..(first + 6)
        new(**fields, starts: openings.starts(dates), google_down: false)
      rescue ::Calendar::Error
        new(**fields, starts: openings.starts_without_google(dates), google_down: true)
      end

      # The first date of a week param (YYYY-MM-DD), else today in tz.
      def self.first(param, zone)
        ::Date.iso8601(param.to_s)
      rescue ::Date::Error
        ::Time.current.in_time_zone(zone).to_date
      end

      # Each of the 7 dates with its starts, in tz, in order.
      def days
        local = starts.map { |start| start.in_time_zone(tz) }
        groups = local.group_by(&:to_date)
        (first..(first + 6)).map { |date| [date, groups.fetch(date, [])] }
      end

      # The first date of the week before.
      def previous = first - 7

      # The first date of the week after.
      def following = first + 7
    end
  public_constant :Week
end
