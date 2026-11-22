# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# The mail pack's public API (mail §I). Its namespace is `Mailing`, since
# the mail gem owns `::Mail`. Delivery is synchronous: the callers send
# from their own jobs (.:V6, .:V8) or, for the magic link, the request.
module Mailing
  BOOKING_KINDS = %i[confirmation reschedule cancel reminder].freeze
  public_constant :BOOKING_KINDS

  module_function

  # Sends one kind of mail over SMTP (mail §I): :magic_link with a
  # Mailing::Login, or a BOOKING_KINDS kind with a Mailing::Booking, which
  # goes to the booker and, as a separate message, to the owner.
  def deliver(kind, subject)
    return ::Mailing::LoginMailer.with(login: subject).magic_link.deliver_now if kind == :magic_link
    raise(::ArgumentError, "no mail kind #{kind.inspect}") if ::Mailing::BOOKING_KINDS.exclude?(kind)

    %i[booker owner].each { |to| ::Mailing::BookingMailer.with(booking: subject, to:).public_send(kind).deliver_now }
  end

  # The owner's address (root §I CALENDEX_OWNER_EMAIL): ORGANIZER of every
  # .ics (.:V7), sender and recipient of the owner's copies.
  def owner_email = ::Rails.configuration.x.mailing.owner_email

  # RFC 5545 text for a Mailing::Booking; method 'REQUEST' | 'CANCEL'.
  def ics(booking, method:, sequence:) = ::Mailing::Ics.new(booking, method:, sequence:).to_s
end
