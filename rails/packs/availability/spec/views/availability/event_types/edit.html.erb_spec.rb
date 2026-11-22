# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

::RSpec.describe('availability/event_types/edit') do
  let(:event_type) { create(:availability_event_type, name: 'Intro') }

  it 'names the event type being edited' do
    render(template: 'availability/event_types/edit', locals: { event_type: })
    expect(rendered).to(have_css('h1', text: 'Edit Intro'))
  end

  it 'keeps the stored name while a refused rename shows' do
    event_type.name = ''
    render(template: 'availability/event_types/edit', locals: { event_type: })
    expect(rendered).to(have_css('h1', text: 'Edit Intro'))
  end

  it 'sends the form to the event type' do
    render(template: 'availability/event_types/edit', locals: { event_type: })
    expect(rendered).to(have_css("form#event-type-form[action='/admin/event_types/#{event_type.id}']"))
  end
end
