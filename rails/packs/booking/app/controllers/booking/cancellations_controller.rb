# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Booking
  # POST /b/:token/cancel (root §I): cancels, 303 /b/:token. The calendar
  # event is deleted and METHOD:CANCEL mailed by NoticeJob (.:V7). A second
  # cancel changes nothing and mails nothing.
  class CancellationsController < ::Booking::TokenController
    # Cancels the booking.
    def create
      notify if booking.cancel
      back
    end

    private

    # Queues the calendar delete and cancel mail, and announces it.
    def notify
      ::Booking::NoticeJob.perform_later(booking.id, 'cancel', ::Booking::Token.seal(params[:token]))
      ::Booking.announce(:cancelled, booking)
    end
  end
end
