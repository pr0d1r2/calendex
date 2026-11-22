# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../../support/booking'

# The 7 days of slot buttons (root §I `<button id="slot-<unix>">`).
::RSpec.describe('booking/_days') do
  let(:first) { ::BookingSpec::FIRST               }
  let(:slot)  { "#slot-#{::BookingSpec::FIRST_ID}" }

  # Renders the partial for two Monday starts in that zone.
  def show(zone = 'Europe/Warsaw', google_down: false)
    week = ::BookingSpec.week([first, first + 30.minutes], zone:, google_down:)
    render(partial: 'booking/days', locals: { week:, path: '/intro-30' })
  end

  it 'gives each slot a submit button named start_at, id slot-<unix>' do
    show
    expect(rendered).to(have_css("button#{slot}[type='submit'][name='start_at'][value='2026-12-07T08:00:00Z']"))
  end

  it 'shows the times in the zone' do
    show
    expect(rendered).to(have_css(slot, text: '09:00'))
  end

  it 'shows them in UTC for tz=UTC' do
    show('UTC')
    expect(rendered).to(have_css(slot, text: '08:00'))
  end

  it 'has a section per date' do
    show
    expect(rendered).to(have_css('section[id^="day-"]', count: 7))
  end

  it 'says so on a date without slots' do
    show
    expect(rendered).to(have_css('#day-2026-12-08', text: 'No free times'))
  end

  it 'links the next week in the same tz' do
    show
    expect(rendered).to(have_link('Next week', href: '/intro-30?tz=Europe%2FWarsaw&week=2026-12-14'))
  end

  it 'links the previous week in the same tz' do
    show
    expect(rendered).to(have_link('Previous week', href: '/intro-30?tz=Europe%2FWarsaw&week=2026-11-30'))
  end

  it 'says nothing of Google while it answers' do
    show
    expect(rendered).to(have_no_css('#google-notice'))
  end

  it 'says when Google busy is left out (.:V5)' do
    show(google_down: true)
    expect(rendered).to(have_css('#google-notice'))
  end
end
