# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../../../support/booking'

# GET /b/:token/reschedule (root §I): the slot page posting start_at.
::RSpec.describe('booking/reschedules/new') do
  before do
    allow(view).to(receive(:protect_against_forgery?).and_return(true))
    week = ::BookingSpec.week([::BookingSpec::FIRST])
    render(template: 'booking/reschedules/new', locals: { week:, token: 'tok' })
  end

  it 'posts the slot buttons to /b/:token/reschedule' do
    expect(rendered).to(have_css("form#reschedule-form[action='/b/tok/reschedule'] button#slot-#{::BookingSpec::FIRST_ID}"))
  end

  it 'carries a CSRF token (.:V11)' do
    expect(rendered).to(have_css("#reschedule-form input[name='authenticity_token']", visible: :hidden))
  end

  it 'names the event type and links back' do
    expect(rendered).to(have_css('h1', text: 'Intro call').and(have_link(href: '/b/tok')))
  end

  it 'pages weeks on the reschedule path' do
    expect(rendered).to(have_link('Next week', href: '/b/tok/reschedule?tz=UTC&week=2026-12-14'))
  end
end
