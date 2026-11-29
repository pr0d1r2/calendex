# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# The booking pack's public API (booking §I) for the packs after it
# (reminder, rails/packs C1). Bookings are handed out as values, never
# records. Every change is announced inside its write's transaction as an
# ActiveSupport::Notifications event named in EVENTS, payload `{ id:,
# sequence:, start_at: }` as written, so reminder can follow bookings
# without booking knowing reminder, and queue its job in that transaction
# (.:V8): a listener that raises rolls the write back.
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

  # Announces a change of a booking (EVENTS key), inside its write's
  # transaction.
  def announce(event, booking)
    payload = { id: booking.id, sequence: booking.sequence, start_at: booking.start_at }
    ::ActiveSupport::Notifications.instrument(::Booking::EVENTS[event], payload)
  end
end
