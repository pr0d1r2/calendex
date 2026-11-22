# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

# The booker token (.:V9).
::RSpec.describe(::Booking::Token) do
  let(:token) { described_class.generate }

  it 'is 256 random bits, urlsafe base64' do
    expect(token).to(match(/\A[\w-]{43}\z/))
  end

  it 'differs every time' do
    expect(token).not_to(eq(described_class.generate))
  end

  it 'digests to the hex SHA-256' do
    expect(described_class.digest('abc')).to(eq(::Digest::SHA256.hexdigest('abc')))
  end

  describe 'seal' do
    let(:sealed) { described_class.seal(token) }

    it 'hides the token' do
      expect(sealed).not_to(include(token))
    end

    it 'opens to the token' do
      expect(described_class.unseal(sealed)).to(eq(token))
    end

    it 'opens nil to nil' do
      expect(described_class.unseal(nil)).to(be_nil)
    end

    it 'opens a forged value to nil' do
      expect(described_class.unseal("#{sealed}x")).to(be_nil)
    end
  end
end
