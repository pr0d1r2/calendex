# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# The reminder pack's public API (reminder §I). It follows booking's
# changes (Booking::EVENTS), announced inside each write's transaction,
# and queues the reminder at start - 24 h in that transaction (.:V8, B1):
# one per booking and SEQUENCE, from the event's SEQUENCE and start, never
# a re-read. Nothing is ever dequeued: Reminder::ReminderJob sends nothing
# once the booking is cancelled, rescheduled or started (reminder:V1,
# reminder:V2).
module Reminder
  LEAD = 24.hours
  public_constant :LEAD

  FOLLOWED = ::Booking::EVENTS.values_at(:booked, :rescheduled).freeze
  public_constant :FOLLOWED

  module_function

  # Subscribes to booking's booked and rescheduled events (once, at boot).
  def follow = ::Reminder::FOLLOWED.each { ::ActiveSupport::Notifications.subscribe(it, ::Reminder.method(:changed)) }

  # A followed event (name, start, finish, id, payload `{ id:, sequence:,
  # start_at: }`).
  def changed(*, payload) = schedule(**payload)

  # Queues the reminder for the booking with that id, at that SEQUENCE and
  # start, at start - 24 h; none once start - 24 h is past (made, or moved,
  # less than 24 h before its start: reminder:V1).
  def schedule(id:, sequence:, start_at:)
    send_at = start_at - ::Reminder::LEAD
    ::Reminder::ReminderJob.set(wait_until: send_at).perform_later(id, sequence, start_at) unless send_at.past?
  end
end
