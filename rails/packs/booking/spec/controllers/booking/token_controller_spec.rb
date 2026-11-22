# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

# Base of the /b/:token pages; its lookup runs in the pages' own specs.
::RSpec.describe(::Booking::TokenController) do
  it 'is a booker page' do
    expect(described_class.superclass).to(eq(::Booking::PageController))
  end

  it 'finds the booking before any action' do
    expect(described_class._process_action_callbacks.map(&:filter)).to(include(:find_booking))
  end
end
