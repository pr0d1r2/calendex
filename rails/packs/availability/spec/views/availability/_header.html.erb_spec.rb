# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

# The top of every availability admin page.
::RSpec.describe('availability/_header') do
  # Renders the header as a page with that heading does.
  def render_header = render(partial: 'availability/header', locals: { heading: 'Event types' })

  it 'shows the heading' do
    render_header
    expect(rendered).to(have_css('h1', text: 'Event types'))
  end

  it 'titles the page' do
    render_header
    expect(view.content_for(:title)).to(eq('Event types - Calendex'))
  end

  it 'links every admin page (root §I)' do
    render_header
    hrefs = %w[/admin /admin/event_types /admin/availability /admin/overrides /admin/calendar]
    expect(hrefs.map { |href| rendered.include?("href=\"#{href}\"") }).to(all(be(true)))
  end

  it 'carries the sign-out form' do
    render_header
    expect(rendered).to(have_css('form#logout-form'))
  end

  it 'shows no notice by default' do
    render_header
    expect(rendered).to(have_no_css('#notice'))
  end

  it 'shows the flash notice' do
    flash[:notice] = t('availability.event_types.saved')
    render_header
    expect(rendered).to(have_css('#notice', text: 'Event type saved.'))
  end
end
