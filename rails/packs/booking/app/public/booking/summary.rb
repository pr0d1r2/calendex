# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Booking
  # A booking as the other packs see it (booking §I): times UTC (.:V4), `tz`
  # the booker's zone, `created_at` when it was booked and `cancelled_at`
  # nil while active (what the reminder needs, .:V8).
  Summary =
    ::Data.define(:id, :event_type_id, :start_at, :end_at, :name, :email, :tz, :created_at, :cancelled_at) do
      # The summary of a bookings row.
      def self.from(booking) = new(**booking.slice(*members).symbolize_keys)

      # Whether it is still on.
      def active? = cancelled_at.blank?
    end
  public_constant :Summary
end
