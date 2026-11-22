# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

::RSpec.describe('availability/event_types/new') do
  before { render(template: 'availability/event_types/new', locals: { event_type: ::Availability::EventType.new }) }

  it 'names the page' do
    expect(rendered).to(have_css('h1', text: 'New event type'))
  end

  it 'posts the form to /admin/event_types' do
    expect(rendered).to(have_css("form#event-type-form[action='/admin/event_types']"))
  end
end
