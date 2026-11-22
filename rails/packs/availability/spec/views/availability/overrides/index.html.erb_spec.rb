# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

# /admin/overrides: field names override[date|start_time|end_time|kind] (root §I).
::RSpec.describe('availability/overrides/index') do
  let(:override) { create(:availability_date_override, kind: 'add', start_time: '18:00', end_time: '20:00') }

  # Renders the page for those overrides with that form record.
  def render_page(ranges: [override], range: ::Availability::DateOverride.new)
    allow(view).to(receive(:protect_against_forgery?).and_return(true))
    render(template: 'availability/overrides/index', locals: { ranges:, range: })
  end

  it 'shows each override by date, wall-clock hours and kind' do
    render_page
    row = "#overrides tr#override-#{override.id}"
    expect(rendered).to(have_css(row, text: /December 24, 2026\s*18:00-20:00\s*Add hours/))
  end

  it 'names the zone the hours are in (.:V4)' do
    render_page
    expect(rendered).to(have_css('#time-zone', text: 'Europe/Warsaw'))
  end

  it 'deletes with a CSRF-protected DELETE (.:V11)' do
    render_page
    form = "form#delete-override-#{override.id}[action='/admin/overrides/#{override.id}']"
    expect(rendered).to(have_css("#{form} input[name='authenticity_token']", visible: :hidden))
  end

  it 'posts the form to /admin/overrides' do
    render_page
    fields = %w[date start_time end_time kind].map { |field| "[name='override[#{field}]']" }
    expect(rendered).to(have_css("form#override-form[action='/admin/overrides'] #{fields.join(' ~ ')}"))
  end

  it 'offers both kinds' do
    render_page
    expect(rendered).to(have_select('override[kind]', options: ['Add hours', 'Remove hours']))
  end
end
