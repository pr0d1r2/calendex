# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

::RSpec.describe(::Availability::Schedule) do
  it 'holds the zone, the weekly ranges and the overrides' do
    schedule = described_class.new(time_zone: 'Europe/Warsaw', weekly: [], overrides: [])
    expect(schedule.to_h).to(eq(time_zone: 'Europe/Warsaw', weekly: [], overrides: []))
  end
end
