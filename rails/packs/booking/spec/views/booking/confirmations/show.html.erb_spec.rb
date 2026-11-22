# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../../../support/booking'

# GET /b/:token (root §I).
::RSpec.describe('booking/confirmations/show') do
  let(:booking) { build(:booking, start_at: ::BookingSpec::FIRST, meet_url: 'https://meet.example/x') }

  # Renders the page for the booking, CSRF on.
  def show
    allow(view).to(receive(:protect_against_forgery?).and_return(true))
    render(template: 'booking/confirmations/show', locals: { booking:, title: 'Intro call', token: 'tok' })
  end

  it 'shows what was booked' do
    show
    expect(rendered).to(have_css('#booking-status[data-status="active"]', text: 'Booked: Intro call'))
  end

  it 'shows when, in the booker zone' do
    show
    expect(rendered).to(have_css('#booking-when', text: 'Monday 7 December 2026, 09:00-09:30'))
  end

  it 'posts cancel to /b/:token/cancel with a CSRF token (.:V11)' do
    show
    token_field = "form#cancel-form[action='/b/tok/cancel'] input[name='authenticity_token']"
    expect(rendered).to(have_css(token_field, visible: :hidden))
  end

  it 'links the reschedule page and the Meet link' do
    show
    expect(rendered).to(have_link(href: '/b/tok/reschedule').and(have_link(href: 'https://meet.example/x')))
  end

  it 'leaves out the Meet link until there is one' do
    booking.meet_url = nil
    show
    expect(rendered).to(have_no_css('#meet-link'))
  end

  context 'when cancelled' do
    before do
      booking.cancelled_at = ::BookingSpec::NOW
      show
    end

    it 'says so' do
      expect(rendered).to(have_css('#booking-status[data-status="cancelled"]', text: 'Cancelled: Intro call'))
    end

    it 'offers neither cancel, reschedule nor Meet' do
      expect(rendered).to(have_no_css('#cancel-form, #reschedule-link, #meet-link'))
    end
  end
end
