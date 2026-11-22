# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Booking
  # POST /:slug/bookings (root §I): 303 /b/:token, 409 when the slot is not
  # free now (booking:V2) or another POST took it first (exclusion
  # constraint, booking:V1, .:V2), 422 for invalid fields, 503 when the
  # fake Google cannot say what is busy (.:V5). The booking commits first;
  # NoticeJob inserts the event and confirms after (.:V6).
  class BookingsController < ::Booking::PageController
    # Books the slot for the booker.
    def create
      offering = ::Availability.event_type(params[:slug])
      return problem(:not_found) unless offering

      form = ::Booking::Request.new(**booking_params, questions: offering.questions)
      form.valid? ? place(offering, form) : invalid(offering, form)
    end

    private

    def booking_params = params.permit(:start_at, :tz, :name, :email, answers: {}).to_h.symbolize_keys

    # Books it when the slot is still free; the constraint settles a race.
    def place(offering, form)
      return taken unless ::Booking::Openings.new(offering, form.zone).free?(form.start_time)

      confirm(*::Booking::Booking.book!(offering, form))
    end

    # Queues the event insert and confirmation; the token only in the
    # Location and, sealed, the job (.:V9).
    def confirm(booking, token)
      ::Booking::NoticeJob.perform_later(booking.id, 'confirmation', ::Booking::Token.seal(token))
      ::Booking.announce(:booked, booking)
      redirect_to(booking_path(token), status: :see_other)
    end

    # The slot page again, with the reasons, 422.
    def invalid(offering, form)
      week = week_of(offering, form.zone || ::Availability.time_zone)
      render('booking/event_types/show', status: :unprocessable_content, locals: { week:, form: })
    end
  end
end
