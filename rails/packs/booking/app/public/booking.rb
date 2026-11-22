# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# The booking pack's public API (booking §I) for the packs after it
# (reminder, rails/packs C1). Bookings are handed out as values, never
# records. Every committed change is announced as an
# ActiveSupport::Notifications event named in EVENTS, payload `{ id: }`,
# so reminder can follow bookings without booking knowing reminder.
module Booking
  EVENTS = { booked: 'booked.booking', rescheduled: 'rescheduled.booking', cancelled: 'cancelled.booking' }.freeze
  public_constant :EVENTS

  module_function

  # The booking with that id as a Booking::Summary, or nil.
  def find(id) = ::Booking::Booking.find_by(id:)&.then { |booking| ::Booking::Summary.from(booking) }

  # The booking with that id as mail sends it (a Mailing::Booking without
  # the /b/:token link, which only the booker holds, .:V9), or nil.
  def mail(id) = ::Booking::Booking.find_by(id:)&.then { |booking| ::Booking::Views.mail(booking) }

  # Active bookings starting within the time range, as Booking::Summary,
  # by start.
  def upcoming(range)
    ::Booking::Booking.active.where(start_at: range).order(:start_at).map { ::Booking::Summary.from(it) }
  end

  # Announces a committed change of a booking (EVENTS key).
  def announce(event, booking)
    ::ActiveSupport::Notifications.instrument(::Booking::EVENTS[event], id: booking.id)
  end
end
