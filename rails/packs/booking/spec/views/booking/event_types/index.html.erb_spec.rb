# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../../../support/booking'

# GET / (root §I).
::RSpec.describe('booking/event_types/index') do
  # Renders the list of those offerings.
  def show(offerings) = render(template: 'booking/event_types/index', locals: { offerings: })

  it 'links each event type by slug' do
    show([::BookingSpec.offering])
    expect(rendered).to(have_link('Intro call', href: '/intro-30'))
  end

  it 'gives its length' do
    show([::BookingSpec.offering])
    expect(rendered).to(have_css('#event-type-intro-30', text: '30 min'))
  end

  it 'says when there is nothing to book' do
    show([])
    expect(rendered).to(have_css('#no-event-types'))
  end
end
