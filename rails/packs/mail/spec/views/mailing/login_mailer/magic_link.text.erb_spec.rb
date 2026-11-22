# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

::RSpec.describe('mailing/login_mailer/magic_link') do
  before do
    without_partial_double_verification { allow(view).to(receive(:login).and_return(build(:mailing_login))) }
    render(template: 'mailing/login_mailer/magic_link', formats: [:text])
  end

  it 'carries the absolute /login/:token link' do
    expect(rendered).to(include('Sign in to calendex: http://localhost:3101/login/t0k3n'))
  end

  it 'states the link is single use and short lived (.:V9)' do
    expect(rendered).to(include('once, within 15 minutes'))
  end
end
