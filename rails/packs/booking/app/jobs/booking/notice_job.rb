# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Booking
  # Brings the owner's calendar in line with a committed booking change, then
  # mails booker and owner (.:V6, .:V7, booking:V3). Kinds:
  # - confirmation: insert the event (Meet link), then confirm;
  # - reschedule: update the event, then mail the new time (SEQUENCE + 1);
  # - cancel: delete the event, then mail METHOD:CANCEL.
  # A Calendar::Error retries with exponential backoff, at most 5 attempts;
  # after the last the mail goes anyway, without a Meet link, and the
  # owner's copy says so. No calendar connected is no failure: the calendar
  # calls answer nil. The token travels sealed (Booking::Token).
  class NoticeJob < ::ApplicationJob
    KINDS = %w[confirmation reschedule cancel].freeze
    public_constant :KINDS

    queue_as :booking_notice

    # Queued inside the writer's transaction, never deferred to its commit
    # (.:V6, B6): a committed booking change always has its job.
    self.enqueue_after_transaction_commit = false

    retry_on ::Calendar::Error, attempts: 5, wait: ->(executions) { 2**executions } do |job, _error|
      job.notify
    end

    # Syncs the calendar for the booking with that id, then mails.
    # A confirmation for a booking cancelled meanwhile does nothing.
    def perform(id, kind, _sealed = nil)
      raise(::ArgumentError, "no notice kind #{kind.inspect}") if ::Booking::NoticeJob::KINDS.exclude?(kind)

      booking = ::Booking::Booking.find(id)
      return if kind == 'confirmation' && booking.cancelled?

      __send__(kind, booking)
      notify
    end

    # Mails this job's kind for its booking as it now stands.
    def notify
      id, kind, sealed = arguments
      booking = ::Booking::Booking.find(id)
      ::Mailing.deliver(kind.to_sym, ::Booking::Views.mail(booking, ::Booking::Token.unseal(sealed)))
    end

    private

    # Inserts the event and keeps its id and Meet link.
    def confirmation(booking)
      event = ::Calendar.insert_event(::Booking::Views.invite(booking))
      booking.update!(google_event_id: event.id, meet_url: event.meet_url) if event
    end

    # Moves the inserted event, if there is one.
    def reschedule(booking)
      event_id = booking.google_event_id
      ::Calendar.update_event(event_id, ::Booking::Views.invite(booking)) if event_id
    end

    # Deletes the inserted event, if there is one.
    def cancel(booking)
      event_id = booking.google_event_id
      ::Calendar.delete_event(event_id) if event_id
    end
  end
end
