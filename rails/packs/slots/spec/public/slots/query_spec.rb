# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

::RSpec.describe(::Slots::Query) do
  it 'holds the inputs of Slots.compute (slots §I fn)' do
    expect(described_class.members).to(eq(%i[offering schedule busy now range tz]))
  end
end
