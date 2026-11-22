# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

# The booker's zone param (root §I `tz`, .:V4).
::RSpec.describe(::Booking::Zone) do
  describe '.name' do
    it 'keeps an IANA zone' do
      expect(described_class.name('America/New_York')).to(eq('America/New_York'))
    end

    it 'keeps UTC' do
      expect(described_class.name('UTC')).to(eq('UTC'))
    end

    it 'refuses an unknown zone' do
      expect(described_class.name('Mars/Olympus')).to(be_nil)
    end

    it 'refuses nil' do
      expect(described_class.name(nil)).to(be_nil)
    end
  end
end
