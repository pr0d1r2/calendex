# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Booking
  # Brings the owner's calendar in line with a committed booking change, then
  # mails booker and owner (.:V6, .:V7, booking:V3). Kinds:
  # - confirmation: insert the event (Meet link), then confirm;
  # - reschedule: update the event, then mail the new time (SEQUENCE + 1);
  # - cancel: delete the event, then mail METHOD:CANCEL.
  # Each step works on the booking as it stands when the job runs, so a
  # job that finds it changed skips or follows (.:V6):
  # - a confirmation of a cancelled booking inserts and mails nothing; an
  #   event inserted while the booking was being cancelled is deleted, its
  #   id never stored (Booking#hold_event);
  # - a reschedule of a cancelled booking leaves the event to the cancel
  #   job and mails nothing; else it moves the event to the stored time;
  # - a cancel forgets the event id once Google deleted it, a gone event
  #   (404 | 410) included.
  # Notice jobs of one booking run one at a time (limits_concurrency on
  # Solid Queue). A Calendar::Error, a malformed reply included, retries
  # with exponential backoff, at most 5 attempts; after the last the mail
  # goes anyway, without a Meet link, and the owner's copy says so. An SMTP
  # failure retries too. A retry repeats no step already done: the job
  # carries the steps it finished (calendar, booker, owner) and the id of
  # an event still to delete. No calendar connected is no failure: the
  # calendar calls answer nil. The token travels sealed (Booking::Token).
  class NoticeJob < ::ApplicationJob
    KINDS = %w[confirmation reschedule cancel].freeze
    public_constant :KINDS

    # The job-data key of the steps done and the event to delete.
    STATE = 'notice_state'
    public_constant :STATE

    queue_as :booking_notice

    # Queued inside the writer's transaction, never deferred to its commit
    # (.:V6, B6): a committed booking change always has its job.
    self.enqueue_after_transaction_commit = false

    limits_concurrency to: 1, key: ->(id, *) { "booking-notice-#{id}" }

    retry_on ::Calendar::Error, attempts: 5, wait: ->(executions) { 2**executions } do |job, _error|
      job.notify
    end

    retry_on(*::Mailing::FAILURES, attempts: 5, wait: ->(executions) { 2**executions })

    # A new job: no step done, no event to delete.
    def initialize(...)
      super
      @done = []
      @orphan = nil
    end

    # Syncs the calendar for the booking with that id, then mails, each
    # step once.
    def perform(id, kind, _sealed = nil)
      raise(::ArgumentError, "no notice kind #{kind.inspect}") if ::Booking::NoticeJob::KINDS.exclude?(kind)

      once('calendar') { __send__(kind, ::Booking::Booking.find(id)) }
      notify
    end

    # Mails this job's kind for its booking as it now stands, to each
    # recipient not mailed yet; nothing about a cancelled booking but its
    # cancel.
    def notify
      booking = ::Booking::Booking.find(arguments.first)
      deliver(::Booking::Views.mail(booking, ::Booking::Token.unseal(arguments.third))) if mails?(booking)
    end

    # The job's data, with the steps done and the event to delete, so a
    # retry carries them.
    def serialize = super.merge(::Booking::NoticeJob::STATE => { done:, orphan: @orphan }.stringify_keys)

    # Restores the job, with the steps done and the event to delete (none
    # for a job queued before they were kept).
    def deserialize(job_data)
      super
      state = job_data.fetch(::Booking::NoticeJob::STATE, {})
      @done = state.fetch('done', [])
      @orphan = state['orphan']
    end

    private

    def kind = arguments.second

    # The steps this job finished, over all its attempts.
    attr_reader :done

    # Whether the booking as it stands gets this kind's mail.
    def mails?(booking) = kind == 'cancel' || !booking.cancelled?

    # Mails the kind to each recipient not mailed yet.
    def deliver(mail)
      ::Mailing::RECIPIENTS.each { |to| once(to.to_s) { ::Mailing.deliver(kind.to_sym, mail, to: [to]) } }
    end

    # Runs the step unless an earlier attempt finished it.
    def once(step)
      return if done.include?(step)

      yield
      done << step
    end

    # Inserts the event of an active booking that has none yet and keeps
    # its id and Meet link while the booking stays active; else deletes it.
    def confirmation(booking)
      return drop_orphan if @orphan
      return if booking.cancelled? || booking.google_event_id

      event = ::Calendar.insert_event(::Booking::Views.invite(booking))
      keep(booking, event) if event
    end

    # Stores the inserted event while the booking is active; else deletes
    # it, remembering its id until Google did.
    def keep(booking, event)
      return if booking.hold_event(event)

      @orphan = event.id
      drop_orphan
    end

    # Deletes the event inserted for a booking cancelled meanwhile.
    def drop_orphan
      ::Calendar.delete_event(@orphan)
      @orphan = nil
    end

    # Moves the inserted event to the booking's time, while it is active.
    def reschedule(booking)
      event_id = booking.google_event_id
      ::Calendar.update_event(event_id, ::Booking::Views.invite(booking)) if event_id && !booking.cancelled?
    end

    # Deletes the inserted event, if there is one, and forgets its id.
    def cancel(booking)
      event_id = booking.google_event_id
      return unless event_id

      ::Calendar.delete_event(event_id)
      booking.drop_event
    end
  end
end
