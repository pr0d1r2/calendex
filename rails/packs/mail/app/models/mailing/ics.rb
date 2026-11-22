# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Mailing
  # RFC 5545 text for one booking (mail:V1, .:V7): UID = booking id, the
  # caller's SEQUENCE, METHOD REQUEST or CANCEL, ORGANIZER = owner. Lines
  # end in CRLF and fold at 75 octets; TEXT values are escaped.
  class Ics
    PRODID = '-//calendex//calendex//EN'
    METHODS = %w[REQUEST CANCEL].freeze
    public_constant :PRODID, :METHODS

    # RFC 5545 value encoding, apart from what goes in it.
    module Text
      module_function

      # TEXT escaping (RFC 5545 3.3.11).
      def escape(value)
        value.gsub(/[\\;,]/) { |char| "\\#{char}" }
             .gsub(/\r?\n/, '\n')
      end

      # A quoted parameter value (RFC 5545 3.2): no DQUOTE, no control.
      def quote(value) = %("#{value.gsub(/[[:cntrl:]"]/, '')}")

      # Folding (RFC 5545 3.1): at most 75 octets a line, continuation
      # lines start with one space, a character is never cut in two.
      def fold(line, limit = 75)
        return line if line.bytesize <= limit

        head = line.byteslice(0, limit).scrub('')
        "#{head}\r\n #{fold(line[head.length..], 74)}"
      end
    end
    public_constant :Text

    def initialize(booking, method:, sequence:)
      raise(::ArgumentError, "method #{method} is not REQUEST or CANCEL") if ::Mailing::Ics::METHODS.exclude?(method)

      @booking = booking
      @method = method
      @sequence = sequence
    end

    # The calendar as CRLF-terminated, folded lines.
    def to_s
      lines.map { |line| "#{::Mailing::Ics::Text.fold(line)}\r\n" }
           .join
    end

    private

    attr_reader :booking, :method, :sequence

    def lines
      head = ['BEGIN:VCALENDAR', 'VERSION:2.0', "PRODID:#{::Mailing::Ics::PRODID}", "METHOD:#{method}"]
      [*head, 'BEGIN:VEVENT', *identity, *times, *people, *details, 'END:VEVENT', 'END:VCALENDAR']
    end

    def identity
      ["UID:#{booking.id}", "SEQUENCE:#{sequence}", "STATUS:#{method == 'CANCEL' ? 'CANCELLED' : 'CONFIRMED'}"]
    end

    def times
      { DTSTAMP: ::Time.current, DTSTART: booking.start_at, DTEND: booking.end_at }
        .map { |name, time| "#{name}:#{time.utc.strftime('%Y%m%dT%H%M%SZ')}" }
    end

    def people
      attendee = "ATTENDEE;CN=#{::Mailing::Ics::Text.quote(booking.name)};RSVP=TRUE:mailto:#{booking.email}"
      ["ORGANIZER:mailto:#{::Mailing.owner_email}", attendee]
    end

    def details
      meet = booking.meet_url
      [
        "SUMMARY:#{::Mailing::Ics::Text.escape(booking.title)}",
        *("LOCATION:#{::Mailing::Ics::Text.escape(meet)}" if meet)
      ]
    end
  end
end
