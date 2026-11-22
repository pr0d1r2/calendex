# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Booking
  # Base of the public booker pages (root §I): the slot week, the booker's
  # zone and the one problem page every refusal renders (404, 409, 410,
  # 422 for a reschedule, 503). Public: no session needed, CSRF checked on
  # every POST by ApplicationController (.:V11).
  class PageController < ::ApplicationController
    # The exclusion constraint refused the insert or move: another POST
    # took the slot first (booking:V1, .:V2).
    rescue_from ::ActiveRecord::ExclusionViolation, with: :taken
    # PostgreSQL broke a deadlock with another racing write on every try
    # (40P01, booking B2): taken, not 500.
    rescue_from ::ActiveRecord::Deadlocked, with: :taken
    # The fake Google could not say what is busy (.:V5).
    rescue_from ::Calendar::Error, with: :unreachable

    private

    # The tz param when it names a zone, else nil.
    def tz_param = ::Booking::Zone.name(params[:tz])

    # The tz param when it names a zone, else the owner's (root §I).
    def booker_zone = tz_param || ::Availability.time_zone

    # The slot week of the offering from the week param (.:V3, .:V5).
    def week_of(offering, zone, except: nil)
      openings = ::Booking::Openings.new(offering, zone, except:)
      ::Booking::Week.build(openings, ::Booking::Week.first(params[:week], zone))
    end

    # The problem page with that status; the message key defaults to it.
    def problem(status, key = status)
      render('booking/problem', status:, locals: { message: t("booking.problem.#{key}") })
    end

    # 409: the slot is not free (booking:V1, V2).
    def taken = problem(:conflict, :taken)

    # 503: nothing booked or moved without Google's busy times (.:V5).
    def unreachable = problem(:service_unavailable, :google)
  end
end
