# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Booking
  module Admin
    # GET /admin (root §I): the owner's bookings from today on, by start,
    # cancelled ones marked (booking:T4). Today is the owner's date in
    # CALENDEX_TIME_ZONE (.:V4). Owner only (.:V11).
    class BookingsController < ::Auth::AdminController
      LIMIT = 500
      public_constant :LIMIT

      # The bookings list.
      def index
        since = ::Time.current.in_time_zone(::Availability.time_zone).beginning_of_day
        bookings = ::Booking::Booking.where(end_at: since..).order(:start_at).limit(::Booking::Admin::BookingsController::LIMIT)
        render(locals: { bookings:, titles: titles(bookings) })
      end

      private

      # Event type names by id, each asked once.
      def titles(bookings)
        bookings.to_set(&:event_type_id).index_with { |id| ::Availability.event_type_by_id(id)&.name }
      end
    end
  end
end
