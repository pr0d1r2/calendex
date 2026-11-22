# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

# Why a save was refused, above the form sent again.
::RSpec.describe('availability/_errors') do
  let(:record) { build(:availability_event_type, name: '') }

  it 'lists each refusal' do
    record.validate
    render(partial: 'availability/errors', locals: { record: })
    expect(rendered).to(have_css('ul#errors li', text: "Name can't be blank"))
  end

  it 'shows nothing for a valid record' do
    render(partial: 'availability/errors', locals: { record: build(:availability_event_type) })
    expect(rendered).to(have_no_css('#errors'))
  end
end
