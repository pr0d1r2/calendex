# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

::RSpec.describe('availability/event_types/index') do
  let(:intro)  { create(:availability_event_type, name: 'Intro', slug: 'intro-30')                 }
  let(:hidden) { create(:availability_event_type, name: 'Hidden', duration_min: 60, active: false) }

  before do
    allow(view).to(receive(:protect_against_forgery?).and_return(true))
    render(template: 'availability/event_types/index', locals: { event_types: [intro, hidden] })
  end

  it 'shows a row per event type' do
    expect(rendered).to(have_css("#event-types tr#event-type-#{intro.id}", text: '30 minutes'))
  end

  it 'tells the inactive ones apart' do
    expect(rendered).to(have_css("tr#event-type-#{hidden.id}", text: 'Inactive'))
  end

  it 'links the booker page of each' do
    expect(rendered).to(have_link('intro-30', href: '/intro-30'))
  end

  it 'links the edit form of each' do
    expect(rendered).to(have_link('Intro', href: "/admin/event_types/#{intro.id}/edit"))
  end

  it 'links the new form' do
    expect(rendered).to(have_link('New event type', href: '/admin/event_types/new'))
  end

  it 'deletes with a CSRF-protected DELETE (.:V11)' do
    form = "form#delete-event-type-#{intro.id}[action='/admin/event_types/#{intro.id}']"
    expect(rendered).to(
      have_css("#{form} input[name='_method'][value='delete']", visible: :hidden)
            .and(have_css("#{form} input[name='authenticity_token']", visible: :hidden))
    )
  end
end
