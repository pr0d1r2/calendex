# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Reminder
  # Mails the reminder to booker and owner at start - 24 h (.:V8), when the
  # booking is still the one it was queued for: active (reminder:V1), at
  # the SEQUENCE it had then, which every reschedule raises, so a moved
  # booking's old reminder sends nothing (reminder:V2), and not started.
  class ReminderJob < ::ApplicationJob
    queue_as :reminder

    # Queued inside the booking write's transaction, never deferred to its
    # commit (.:V8, B1).
    self.enqueue_after_transaction_commit = false

    # Sends the reminder for the booking with that id, unless stale or its
    # start has passed (a queue that ran late).
    def perform(id, _sequence, start_at)
      ::Mailing.deliver(:reminder, ::Booking.mail(id)) if start_at.future? && current?
    end

    private

    # Whether the booking is still active at the SEQUENCE it was queued at.
    def current?
      id, sequence = arguments
      ::Booking.find(id)&.active? && ::Booking.mail(id).sequence == sequence
    end
  end
end
