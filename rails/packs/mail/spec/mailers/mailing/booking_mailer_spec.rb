# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../../support/ical_reader'

::RSpec.describe(::Mailing::BookingMailer) do
  let(:booking) { build(:mailing_booking, sequence: 1)                              }
  let(:moment)  { 'Intro call, Monday 7 December 2026, 10:00-10:30 (Europe/Warsaw)' }

  # One message of that kind for that recipient.
  def message(kind, to, subject = booking) = described_class.with(booking: subject, to:).public_send(kind)

  # The attachment as it goes on the wire: 7 bit, CRLF lines.
  def invite(mail) = ::MailingSpec::IcalReader.parse(mail.attachments['invite.ics'].body.encoded)

  # The plain text part, whether or not an .ics makes the mail multipart.
  def text(mail) = (mail.text_part || mail).body.to_s

  # mail:V2: recipient, subject and body tokens for every booking kind.
  {
    confirmation: ['Confirmed', 'Your booking is confirmed.', 'booked a meeting with you.'],
    reschedule: ['Rescheduled', 'Your booking has moved to a new time.', 'moved their booking.'],
    cancel: ['Cancelled', 'Your booking is cancelled.', 'cancelled their booking.'],
    reminder: ['Reminder', 'Your booking starts in 24 hours.', 'Your meeting with Ada Lovelace']
  }.each do |kind, (verb, booker_line, owner_line)|
    describe "##{kind}" do
      it 'goes to the booker, from the owner' do
        expect(message(kind, :booker)).to(have_attributes(to: ['ada@example.com'], from: ['owner@example.com']))
      end

      it 'goes to the owner as its own message' do
        expect(message(kind, :owner).to).to(eq(['owner@example.com']))
      end

      it 'names the kind, event and time in the booker zone in the subject (.:V4)' do
        expect(message(kind, :booker).subject).to(eq("#{verb}: #{moment}"))
      end

      it 'tells the booker what happened, when and where to manage it' do
        expect(text(message(kind, :booker)))
          .to(include(booker_line, "When: #{moment}", 'meet.google.com/abc-defg-hij', 'Reschedule or cancel: http://localhost:3101/b/abc123'))
      end

      it 'tells the owner who did it, without the booker link' do
        body = text(message(kind, :owner))
        expect([body, body.include?('/b/abc123')]).to(match([include(owner_line, 'ada@example.com'), false]))
      end
    end
  end

  describe 'the .ics attached (mail:V1, .:V7)' do
    it 'requests the event on confirmation with the booking SEQUENCE' do
      event = invite(message(:confirmation, :booker))
      expect([event['METHOD'], event.component('VEVENT')['SEQUENCE']]).to(eq(%w[REQUEST 1]))
    end

    it 'requests the same UID on reschedule with the caller SEQUENCE' do
      event = invite(message(:reschedule, :owner, build(:mailing_booking, sequence: 2))).component('VEVENT')
      expect([event['UID'], event['SEQUENCE']]).to(eq(%w[42 2]))
    end

    it 'cancels the event on cancel' do
      expect(invite(message(:cancel, :booker))['METHOD']).to(eq('CANCEL'))
    end

    it 'is sent as text/calendar with its method' do
      expect(message(:cancel, :owner).attachments['invite.ics'].mime_type).to(eq('text/calendar'))
    end

    it 'is not attached to a reminder (.:V8)' do
      expect(message(:reminder, :booker).attachments).to(be_empty)
    end
  end

  describe 'without a Meet link (.:V6)' do
    let(:booking) { build(:mailing_booking, meet_url: nil) }

    it 'tells the owner the calendar event was not created' do
      expect(text(message(:confirmation, :owner))).to(include('No Google Meet link'))
    end

    it 'leaves the Meet line out for the booker' do
      expect(text(message(:confirmation, :booker))).not_to(include('Meet'))
    end
  end

  it 'leaves the booker link out when there is none, as in a reminder (.:V9)' do
    expect(text(message(:reminder, :booker, build(:mailing_booking, url: nil)))).not_to(include('Reschedule or cancel'))
  end
end
