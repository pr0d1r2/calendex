# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

::RSpec.describe(::Auth::LoginToken) do
  include ::ActiveSupport::Testing::TimeHelpers

  subject(:login_token) { build(:auth_login_token) }

  it { is_expected.to(validate_presence_of(:token_sha256)) }
  it { is_expected.to(validate_uniqueness_of(:token_sha256)) }
  it { is_expected.to(validate_length_of(:token_sha256).is_equal_to(64)) }
  it { is_expected.to(validate_presence_of(:expires_at)) }

  describe '.issue (auth:V1, .:V9)' do
    let(:token) { described_class.issue }

    it 'hands out a URL-safe token of at least 128 random bits' do
      expect(::Base64.urlsafe_decode64(token).bytesize * 8).to(be >= 128)
    end

    it 'stores only the SHA-256 of the token' do
      digest = ::Digest::SHA256.hexdigest(token)
      expect(described_class.sole.token_sha256).to(eq(digest))
    end

    it 'never stores the token itself' do
      token
      expect(described_class.where(token_sha256: token)).not_to(exist)
    end

    it 'expires 15 minutes after issue' do
      freeze_time
      token
      expect(described_class.sole.expires_at).to(eq(15.minutes.from_now))
    end

    it 'hands out a different token each time' do
      expect(
        ::Array.new(3) { described_class.issue }
        .uniq.size
      ).to(eq(3))
    end
  end

  describe '.redeem (auth:V1, .:V9)' do
    before { freeze_time }

    let!(:token) { described_class.issue }

    it 'is true for a fresh token' do
      expect(described_class.redeem(token)).to(be(true))
    end

    it 'marks the token used' do
      freeze_time
      described_class.redeem(token)
      expect(described_class.sole.used_at).to(eq(::Time.current))
    end

    it 'is single use' do
      described_class.redeem(token)
      expect(described_class.redeem(token)).to(be(false))
    end

    it 'is false 15 minutes after issue' do
      travel(15.minutes)
      expect(described_class.redeem(token)).to(be(false))
    end

    it 'is true just inside 15 minutes' do
      travel(15.minutes - 1.second)
      expect(described_class.redeem(token)).to(be(true))
    end

    it 'is false for a token never issued' do
      expect(described_class.redeem('not-a-token')).to(be(false))
    end

    it 'is false for the stored digest itself' do
      expect(described_class.redeem(described_class.sole.token_sha256)).to(be(false))
    end
  end
end
