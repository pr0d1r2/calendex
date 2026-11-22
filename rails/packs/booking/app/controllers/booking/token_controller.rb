# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Booking
  # Base of the /b/:token pages (root §I): finds the booking by the SHA-256
  # of the token (.:V9). Unknown is 404; once the booking started the token
  # is gone, 410 (booking:V4).
  class TokenController < ::Booking::PageController
    before_action :find_booking

    private

    attr_reader :booking

    def find_booking
      @booking = ::Booking::Booking.with_token(params[:token])
      return problem(:not_found) unless booking

      problem(:gone) if booking.started?
    end

    # 303 back to the booking's page.
    def back = redirect_to(booking_path(params[:token]), status: :see_other)
  end
end
