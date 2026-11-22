# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

::RSpec.describe(::Availability::Weekly) do
  it 'holds the weekday and the HH:MM wall-clock range' do
    weekly = described_class.new(weekday: 1, start_time: '09:00', end_time: '17:00')
    expect(weekly.to_h).to(eq(weekday: 1, start_time: '09:00', end_time: '17:00'))
  end
end
