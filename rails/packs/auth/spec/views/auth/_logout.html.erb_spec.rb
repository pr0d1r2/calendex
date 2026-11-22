# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

# The sign-out button admin pages render with `render('auth/logout')`.
::RSpec.describe('auth/_logout') do
  before do
    allow(view).to(receive(:protect_against_forgery?).and_return(true))
    render(partial: 'auth/logout')
  end

  it 'posts to /logout (root §I)' do
    expect(rendered).to(have_css("form#logout-form[action='/logout'][method='post'] button", text: 'Sign out'))
  end

  it 'carries a CSRF token (.:V11)' do
    expect(rendered).to(have_field('authenticity_token', type: :hidden))
  end
end
