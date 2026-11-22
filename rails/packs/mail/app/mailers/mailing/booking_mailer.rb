# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Mailing
  # Booking mail (root §I): one message per recipient, `to: :booker` or
  # `to: :owner`, from one `notice` template. Confirmation and reschedule
  # carry a METHOD:REQUEST .ics, cancel a METHOD:CANCEL one, all with the
  # booking's SEQUENCE (.:V7); the reminder carries none (.:V8).
  class BookingMailer < ::Mailing::ApplicationMailer
    helper_method :booking, :owner?, :intro, :moment

    # Booked (.:V6).
    def confirmation = notify('REQUEST')

    # Moved: same UID, the caller's new SEQUENCE (.:V7).
    def reschedule = notify('REQUEST')

    # Cancelled (.:V7).
    def cancel = notify('CANCEL')

    # 24 h before the start (.:V8).
    def reminder = notify(nil)

    private

    def booking = params[:booking]

    def owner? = params[:to] == :owner

    def notify(method)
      attach(method) if method
      mail(to: recipient, subject: default_i18n_subject(when: moment), template_name: 'notice')
    end

    def recipient = owner? ? ::Mailing.owner_email : booking.email

    def attach(method)
      ics = ::Mailing.ics(booking, method:, sequence: booking.sequence)
      attachments['invite.ics'] = { mime_type: "text/calendar; method=#{method}", content: ics }
    end

    # The opening line: what happened, worded for this recipient.
    def intro
      subject = booking
      t(".#{owner? ? 'owner' : 'booker'}", name: subject.name, email: subject.email)
    end

    # Event and time in the booker's zone, for subject and body (.:V4).
    def moment
      subject = booking
      start = l(subject.local_start, format: :mailing)
      finish = l(subject.local_end, format: :mailing_clock)
      t('mailing.moment', title: subject.title, start:, end: finish, zone: subject.time_zone)
    end
  end
end
