# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

# The event type form: field names event_type[<column>] (root §I).
::RSpec.describe('availability/event_types/_form') do
  let(:event_type) { ::Availability::EventType.new }

  # Renders the form for that record, sent to that url.
  def render_form(record = event_type, url: '/admin/event_types')
    render(partial: 'availability/event_types/form', locals: { event_type: record, url: })
  end

  it 'posts every field under event_type[...]' do
    render_form
    names = ::Availability::EventTypesController::FIELDS
    expect(names.map { |name| rendered.include?("name=\"event_type[#{name}]\"") }).to(all(be(true)))
  end

  it 'posts a new one to the url given' do
    render_form
    expect(rendered).to(have_css("form#event-type-form[action='/admin/event_types'][method='post']"))
  end

  it 'patches a stored one' do
    record = create(:availability_event_type)
    render_form(record, url: "/admin/event_types/#{record.id}")
    expect(rendered).to(have_css("form#event-type-form input[name='_method'][value='patch']", visible: :hidden))
  end

  it 'carries a CSRF token (.:V11)' do
    allow(view).to(receive(:protect_against_forgery?).and_return(true))
    render_form
    expect(rendered).to(have_field('authenticity_token', type: :hidden))
  end

  it 'shows the questions as text' do
    render_form(build(:availability_event_type, questions_text: 'Topic *'))
    expect(rendered).to(have_field('event_type[questions_text]', with: 'Topic *'))
  end

  it 'shows why a save was refused' do
    event_type.validate
    render_form
    expect(rendered).to(have_css('#errors'))
  end
end
