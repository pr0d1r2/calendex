# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

::RSpec.describe(::Calendar::Invite) do
  it 'holds what an event needs from a booking' do
    expect(described_class.members).to(eq(%i[id summary start_at end_at email]))
  end
end
