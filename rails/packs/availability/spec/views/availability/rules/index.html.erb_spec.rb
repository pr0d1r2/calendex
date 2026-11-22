# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

# /admin/availability: field names rule[weekday|start_time|end_time] (root §I).
::RSpec.describe('availability/rules/index') do
  let(:rule) { create(:availability_rule, weekday: 0, start_time: '10:00', end_time: '14:30') }

  # Renders the page for those ranges with that form record.
  def render_page(ranges: [rule], range: ::Availability::AvailabilityRule.new)
    allow(view).to(receive(:protect_against_forgery?).and_return(true))
    render(template: 'availability/rules/index', locals: { ranges:, range: })
  end

  it 'shows each range by day name and wall-clock hours' do
    render_page
    expect(rendered).to(have_css("#rules tr#rule-#{rule.id}", text: /Sunday\s*10:00-14:30/))
  end

  it 'names the zone the hours are in (.:V4)' do
    render_page
    expect(rendered).to(have_css('#time-zone', text: 'Europe/Warsaw'))
  end

  it 'deletes with a CSRF-protected DELETE (.:V11)' do
    render_page
    form = "form#delete-rule-#{rule.id}[action='/admin/availability/#{rule.id}']"
    expect(rendered).to(have_css("#{form} input[name='_method'][value='delete']", visible: :hidden))
  end

  it 'posts the form to /admin/availability' do
    render_page
    fields = %w[weekday start_time end_time].map { |field| "[name='rule[#{field}]']" }
    expect(rendered).to(have_css("form#rule-form[action='/admin/availability'] #{fields.join(' ~ ')}"))
  end

  it 'offers the weekdays Monday first, as 0 Sunday .. 6 Saturday' do
    render_page
    expect(rendered).to(have_select('rule[weekday]', options: ::Date::DAYNAMES.rotate))
  end

  it 'shows why a range was refused' do
    render_page(range: build(:availability_rule, end_time: '08:00').tap(&:validate))
    expect(rendered).to(have_css('#errors', text: 'must be after the start time'))
  end
end
