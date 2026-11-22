# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

# The /admin/calendar page (root §I).
::RSpec.describe('calendar/connections/show') do
  # Renders the page, connected or not.
  def show(connected:) = render(template: 'calendar/connections/show', locals: { connected: })

  context 'when disconnected' do
    before { show(connected: false) }

    it 'links to the connect endpoint, outside Turbo' do
      expect(rendered).to(have_css("a#calendar-connect[href='/admin/calendar/connect'][data-turbo='false']"))
    end

    it 'says the calendar is not connected' do
      expect(rendered).to(have_css("#calendar-status[data-connected='false']", text: 'Not connected'))
    end

    it 'offers no disconnect form' do
      expect(rendered).to(have_no_css('#calendar-disconnect-form'))
    end
  end

  context 'when connected' do
    before do
      allow(view).to(receive(:protect_against_forgery?).and_return(true))
      show(connected: true)
    end

    it 'posts the disconnect form to /admin/calendar/disconnect' do
      expect(rendered).to(have_css("form#calendar-disconnect-form[action='/admin/calendar/disconnect'][method='post']"))
    end

    it 'carries a CSRF token in the disconnect form (.:V11)' do
      expect(rendered).to(have_css('#calendar-disconnect-form input[name="authenticity_token"]', visible: :hidden))
    end

    it 'says the calendar is connected' do
      expect(rendered).to(have_css("#calendar-status[data-connected='true']", text: 'Connected'))
    end

    it 'offers no connect link' do
      expect(rendered).to(have_no_css('#calendar-connect'))
    end
  end

  it 'shows each flash message under its kind' do
    flash[:alert] = t('calendar.connections.create.failed')
    show(connected: false)
    expect(rendered).to(have_css('#calendar-alert', text: 'Google did not connect'))
  end

  it 'has the sign-out form every admin page has' do
    show(connected: false)
    expect(rendered).to(have_css('form#logout-form'))
  end
end
