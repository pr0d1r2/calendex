# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

# The calendar pack's public API (calendar §I).
::RSpec.describe(::Calendar) do
  it 'names its tables calendar_*' do
    expect(::Calendar::Credential.table_name).to(eq('calendar_credentials'))
  end
end
