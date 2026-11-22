# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Booking
  # The booker's way in (root §I): GET / lists the active event types,
  # GET /:slug?week&tz shows 7 days of free slots (.:V3, .:V4, .:V5).
  class EventTypesController < ::Booking::PageController
    # GET /: the active event types, by name.
    def index = render(locals: { offerings: ::Availability.event_types })

    # GET /:slug: the slot page; an unknown or inactive slug is 404.
    def show
      offering = ::Availability.event_type(params[:slug])
      return problem(:not_found) unless offering

      tz = booker_zone
      render(locals: { week: week_of(offering, tz), form: ::Booking::Request.new(tz:) })
    end
  end
end
