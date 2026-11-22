# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Booking
  # A booking as the other packs take it: calendar's Calendar::Invite and
  # mail's Mailing::Booking, built from the record (rails/packs C1: those
  # packs know no booking). The title is the event type's name.
  module Views
    module_function

    # The event the owner's calendar holds for it (.:V6, .:V7).
    def invite(booking)
      fields = booking.slice(:id, :start_at, :end_at, :email).symbolize_keys
      ::Calendar::Invite.new(**fields, summary: title(booking))
    end

    # The mail value; url is the booker's /b/:token page when the raw token
    # is at hand (.:V9), else nil.
    def mail(booking, token = nil)
      fields = booking.slice(:id, :start_at, :end_at, :name, :email, :meet_url, :sequence).symbolize_keys
      ::Mailing::Booking.new(**fields, title: title(booking), time_zone: booking.tz, url: url(token))
    end

    # The event type's name, kept even when it was switched off.
    def title(booking) = ::Availability.event_type_by_id(booking.event_type_id)&.name || ::I18n.t('booking.untitled')

    # The absolute /b/:token link on the local server, or nil.
    def url(token) = token && "#{::Rails.configuration.x.booking.base_url}/b/#{token}"
  end
end
