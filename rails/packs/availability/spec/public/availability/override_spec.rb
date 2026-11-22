# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

::RSpec.describe(::Availability::Override) do
  it 'holds the date, the HH:MM wall-clock range and the kind' do
    values = [::Date.new(2026, 12, 24), '09:00', '12:00', :remove]
    expect(described_class.new(*values).to_h.values).to(eq(values))
  end
end
