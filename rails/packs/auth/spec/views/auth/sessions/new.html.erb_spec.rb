# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

::RSpec.describe('auth/sessions/new') do
  it 'posts the email field to /login (root §I)' do
    render
    form = "form#login-form[action='/login'][method='post']"
    expect(rendered).to(have_css("#{form} input#email[name='email'][type='email']"))
  end

  it 'carries a CSRF token in the form (.:V11)' do
    allow(view).to(receive(:protect_against_forgery?).and_return(true))
    render
    expect(rendered).to(have_field('authenticity_token', type: :hidden))
  end

  it 'shows no notice by default' do
    render
    expect(rendered).to(have_no_css('#login-notice'))
  end

  it 'shows the flash notice' do
    flash[:notice] = t('auth.sessions.create.sent')
    render
    expect(rendered).to(have_css('#login-notice', text: 'a sign-in link is on its way'))
  end
end
