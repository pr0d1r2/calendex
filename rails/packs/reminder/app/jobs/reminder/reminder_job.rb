# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Reminder
  # Mails the reminder to booker and owner at start - 24 h (.:V8), when the
  # booking is still the one it was queued for: active (reminder:V1) and at
  # the SEQUENCE it had then, which every reschedule raises, so a moved
  # booking's old reminder sends nothing (reminder:V2).
  class ReminderJob < ::ApplicationJob
    queue_as :reminder

    # Sends the reminder for the booking with that id, unless stale.
    def perform(id, _sequence)
      ::Mailing.deliver(:reminder, ::Booking.mail(id)) if current?
    end

    private

    # Whether the booking is still active at the SEQUENCE it was queued at.
    def current?
      id, sequence = arguments
      ::Booking.find(id)&.active? && ::Booking.mail(id).sequence == sequence
    end
  end
end
