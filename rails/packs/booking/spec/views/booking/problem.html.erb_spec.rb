# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

# The page of every booker refusal (404, 409, 410, 422, 503).
::RSpec.describe('booking/problem') do
  before { render(template: 'booking/problem', locals: { message: 'That time is no longer free.' }) }

  it 'shows the message' do
    expect(rendered).to(have_css('#problem', text: 'That time is no longer free.'))
  end

  it 'links back to the start' do
    expect(rendered).to(have_link('Back to the start', href: '/'))
  end
end
