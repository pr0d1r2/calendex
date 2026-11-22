# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Booking
  # GET /b/:token (root §I): the booking, with cancel and reschedule while
  # it is active, or that it was cancelled.
  class ConfirmationsController < ::Booking::TokenController
    # The confirmation page.
    def show = render(locals: { booking:, title: ::Booking::Views.title(booking), token: params[:token] })
  end
end
