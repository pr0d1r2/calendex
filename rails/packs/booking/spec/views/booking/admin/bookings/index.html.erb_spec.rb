# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../../../../support/booking'

# GET /admin (root §I, booking:T4).
::RSpec.describe('booking/admin/bookings/index') do
  let(:booking) { build_stubbed(:booking, start_at: ::BookingSpec::FIRST, event_type_id: 7)     }
  let(:row)     { "#bookings #booking-#{booking.id}"                                            }

  # Renders the list of those bookings with those event type names.
  def show(bookings, titles = { 7 => 'Intro call' })
    render(template: 'booking/admin/bookings/index', locals: { bookings:, titles: })
  end

  it 'shows when, in the owner zone' do
    show([booking])
    expect(rendered).to(have_css(row, text: 'Monday 7 December 2026, 09:00-09:30'))
  end

  it 'shows what and who' do
    show([booking])
    expect(rendered).to(have_css(row, text: 'Intro call').and(have_link('booker@example.com')))
  end

  it 'marks a booking booked' do
    show([booking])
    expect(rendered).to(have_css(row, text: 'Booked'))
  end

  it 'marks a booking cancelled' do
    booking.cancelled_at = ::BookingSpec::NOW
    show([booking])
    expect(rendered).to(have_css(row, text: 'Cancelled'))
  end

  it 'falls back for an event type that is gone' do
    show([booking], {})
    expect(rendered).to(have_css(row, text: 'Meeting'))
  end

  it 'says when there are none' do
    show([])
    expect(rendered).to(have_css('#no-bookings'))
  end

  it 'has the admin nav and the sign-out form every admin page has' do
    show([])
    expect(rendered).to(have_css('#admin-nav').and(have_css('form#logout-form')))
  end
end
