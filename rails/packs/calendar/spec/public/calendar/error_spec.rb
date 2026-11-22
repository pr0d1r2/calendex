# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

::RSpec.describe(::Calendar::Error) do
  it 'is a StandardError, so callers rescue it as one' do
    expect(described_class.new).to(be_a(::StandardError))
  end
end
