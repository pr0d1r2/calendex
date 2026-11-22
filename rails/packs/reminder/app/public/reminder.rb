# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# The reminder pack's public API (reminder §I). It follows booking's
# committed changes (Booking::EVENTS) and queues one reminder per booking
# at start - 24 h (.:V8). Nothing is ever dequeued: each reminder carries
# the booking's SEQUENCE when it was queued, and Reminder::ReminderJob
# sends nothing once the booking is cancelled or rescheduled (reminder:V1,
# reminder:V2).
module Reminder
  LEAD = 24.hours
  public_constant :LEAD

  FOLLOWED = ::Booking::EVENTS.values_at(:booked, :rescheduled).freeze
  public_constant :FOLLOWED

  module_function

  # Subscribes to booking's booked and rescheduled events (once, at boot).
  def follow = ::Reminder::FOLLOWED.each { ::ActiveSupport::Notifications.subscribe(it, ::Reminder.method(:changed)) }

  # A followed event (name, start, finish, id, payload `{ id: }`).
  def changed(*, payload) = schedule(payload[:id])

  # Queues the reminder for the booking with that id at start - 24 h; none
  # for no booking, a cancelled one, or one whose start - 24 h is already
  # past (made, or moved, less than 24 h before its start: reminder:V1).
  def schedule(id)
    booking = ::Booking.find(id)
    return unless booking&.active?

    send_at = booking.start_at - ::Reminder::LEAD
    return if send_at.past?

    ::Reminder::ReminderJob.set(wait_until: send_at).perform_later(id, ::Booking.mail(id).sequence)
  end
end
