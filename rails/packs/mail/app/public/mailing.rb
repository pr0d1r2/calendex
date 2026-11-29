# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'net/smtp'

# The mail pack's public API (mail §I). Its namespace is `Mailing`, since
# the mail gem owns `::Mail`. Delivery is synchronous: the callers send
# from their own jobs, Booking::NoticeJob and Reminder::ReminderJob
# (.:V6, .:V8), and Auth::MagicLinkJob for the magic link.
module Mailing
  BOOKING_KINDS = %i[confirmation reschedule cancel reminder].freeze
  public_constant :BOOKING_KINDS

  RECIPIENTS = %i[booker owner].freeze
  public_constant :RECIPIENTS

  # What a delivery raises when the SMTP server or the network fails: a
  # caller's job retries these (.:V6).
  FAILURES = [::Net::SMTPError, ::Net::OpenTimeout, ::Net::ReadTimeout, ::SystemCallError, ::IOError].freeze
  public_constant :FAILURES

  module_function

  # Sends one kind of mail over SMTP (mail §I): :magic_link with a
  # Mailing::Login, or a BOOKING_KINDS kind with a Mailing::Booking, which
  # goes to each of `to` (RECIPIENTS: the booker and the owner) as a
  # separate message, so a retried job resends none already sent (.:V6).
  def deliver(kind, subject, to: ::Mailing::RECIPIENTS)
    return ::Mailing::LoginMailer.with(login: subject).magic_link.deliver_now if kind == :magic_link
    raise(::ArgumentError, "no mail kind #{kind.inspect}") if ::Mailing::BOOKING_KINDS.exclude?(kind)

    to.each { |whom| ::Mailing::BookingMailer.with(booking: subject, to: whom).public_send(kind).deliver_now }
  end

  # The owner's address (root §I CALENDEX_OWNER_EMAIL): ORGANIZER of every
  # .ics (.:V7), sender and recipient of the owner's copies.
  def owner_email = ::Rails.configuration.x.mailing.owner_email

  # RFC 5545 text for a Mailing::Booking; method 'REQUEST' | 'CANCEL'.
  def ics(booking, method:, sequence:) = ::Mailing::Ics.new(booking, method:, sequence:).to_s
end
