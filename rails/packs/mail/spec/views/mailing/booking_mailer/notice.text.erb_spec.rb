# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

::RSpec.describe('mailing/booking_mailer/notice') do
  # Renders the template with the mailer's helper methods stubbed.
  def show(owner: false, intro: 'Intro line.', **booking)
    helpers = { booking: build(:mailing_booking, **booking), owner?: owner, intro:, moment: 'Intro call, Monday' }
    without_partial_double_verification { allow(view).to(receive_messages(helpers)) }
    render(template: 'mailing/booking_mailer/notice', formats: [:text])
  end

  it 'opens with the intro and the time' do
    expect(show).to(start_with("Intro line.\n\nWhen: Intro call, Monday\n"))
  end

  it 'gives the booker the Meet link and the booking link' do
    expect(show).to(include('Join with Google Meet: https://meet.google.com/abc-defg-hij', 'Reschedule or cancel: http://localhost:3101/b/abc123'))
  end

  it 'gives the owner the Meet link but not the booker link' do
    expect(show(owner: true)).not_to(include('/b/abc123'))
  end

  it 'tells the owner when there is no Meet link (.:V6)' do
    expect(show(owner: true, meet_url: nil)).to(include('No Google Meet link'))
  end

  it 'says nothing of Meet to the booker without a link' do
    expect(show(meet_url: nil)).not_to(include('Meet'))
  end

  it 'leaves the booker link out without one' do
    expect(show(url: nil)).not_to(include('Reschedule'))
  end

  it 'does not HTML-escape a plain text mail' do
    expect(show(intro: "O'Brien & Co <x@example.com>")).to(include("O'Brien & Co <x@example.com>"))
  end
end
