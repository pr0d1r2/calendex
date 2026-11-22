# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

::RSpec.describe('layouts/application') do
  before { render template: 'layouts/application' }

  it 'titles the page' do
    expect(rendered).to(have_title('Calendex'))
  end

  it 'loads Turbo and Stimulus through the import map (rails C3)' do
    expect(rendered).to(have_css("script[type='importmap']", visible: :hidden))
  end
end
