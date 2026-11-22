# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Booking
  # GET /b/:token/reschedule: the slot page of the booking's event type,
  # its own slot counted free; POST with `start_at`: 303 /b/:token, 409 when
  # not free (booking:V2) or taken meanwhile (booking:V1), 422 for a start
  # that is not ISO 8601, 503 when the fake Google fails (.:V5). Same UID,
  # SEQUENCE + 1; NoticeJob moves the event and mails (.:V7). A cancelled
  # booking cannot move: both answer 303 /b/:token.
  class ReschedulesController < ::Booking::TokenController
    before_action :find_offering, :still_active

    # The slot page in the booker's zone (tz param, else the booking's).
    def new
      week = week_of(offering, tz_param || booking.tz, except: booking.id)
      render(locals: { week:, token: params[:token] })
    end

    # Moves the booking to start_at.
    def create
      start_at = ::Booking::Request.new(start_at: params[:start_at]).start_time
      start_at ? move(start_at) : problem(:unprocessable_content, :start_at)
    end

    private

    attr_reader :offering

    # The booking's event type, switched off or not; gone is 404.
    def find_offering
      @offering = ::Availability.event_type_by_id(booking.event_type_id)
      problem(:not_found) unless offering
    end

    def still_active = booking.cancelled? && back

    # Moves it when the slot is free now, its own slot counted free.
    def move(start_at)
      return taken unless ::Booking::Openings.new(offering, booking.tz, except: booking.id).free?(start_at)

      booking.move_to(start_at)
      moved
    end

    def moved
      ::Booking::NoticeJob.perform_later(booking.id, 'reschedule', ::Booking::Token.seal(params[:token]))
      ::Booking.announce(:rescheduled, booking)
      back
    end
  end
end
