# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# The mail pack's public API (mail §I). Its namespace is `Mailing`, since
# the mail gem owns `::Mail`.
module Mailing
  module_function

  # The owner's address (root §I CALENDEX_OWNER_EMAIL): ORGANIZER of every
  # .ics (.:V7), sender and recipient of the owner's copies.
  def owner_email = ::Rails.configuration.x.mailing.owner_email

  # RFC 5545 text for a Mailing::Booking; method 'REQUEST' | 'CANCEL'.
  def ics(booking, method:, sequence:) = ::Mailing::Ics.new(booking, method:, sequence:).to_s
end
