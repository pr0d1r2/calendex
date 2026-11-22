# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Mailing
  # A booking as mail sees it (mail §I). Mail depends on no pack
  # (rails/packs C1), so booking and reminder build this value from their
  # own records. Times are UTC (.:V4); `time_zone` is the booker's, in
  # which the mail shows them. `url` (the booker's /b/:token page) and
  # `meet_url` may be nil: the raw token exists only while the booker's
  # request runs (.:V9), and the Meet link only once the calendar insert
  # succeeded (.:V6). `sequence` is the .ics SEQUENCE (.:V7).
  Booking =
    ::Data.define(:id, :title, :start_at, :end_at, :name, :email, :time_zone, :url, :meet_url, :sequence) do
      def initialize(url: nil, meet_url: nil, sequence: 0, **)
        super
      end

      # Start in the booker's zone (.:V4).
      def local_start = start_at.in_time_zone(time_zone)

      # End in the booker's zone (.:V4).
      def local_end = end_at.in_time_zone(time_zone)
    end
  public_constant :Booking
end
