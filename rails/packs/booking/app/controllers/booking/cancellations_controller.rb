# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Booking
  # POST /b/:token/cancel (root §I): cancels, 303 /b/:token. The calendar
  # event is deleted and METHOD:CANCEL mailed by NoticeJob, queued with the
  # cancel (.:V6, .:V7). A second cancel changes nothing and mails nothing.
  class CancellationsController < ::Booking::TokenController
    # Cancels the booking and announces it.
    def create
      ::Booking.announce(:cancelled, booking) if booking.cancel(params[:token])
      back
    end
  end
end
