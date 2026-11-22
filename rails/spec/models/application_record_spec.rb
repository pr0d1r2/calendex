# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

::RSpec.describe(::ApplicationRecord) do
  it 'is the abstract base of every model' do
    expect(described_class).to(be_abstract_class)
  end
end
