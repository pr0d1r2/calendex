# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

::RSpec.describe(::Auth) do
  describe '.owner?' do
    it 'is true for a session auth signed in' do
      expect(described_class.owner?(described_class::SESSION_KEY => true)).to(be(true))
    end

    it 'is false for an empty session' do
      expect(described_class.owner?({})).to(be(false))
    end

    it 'is false for any value other than true' do
      expect(described_class.owner?(described_class::SESSION_KEY => 'true')).to(be(false))
    end
  end
end
