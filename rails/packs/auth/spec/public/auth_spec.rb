# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'open3'
require 'rails_helper'

::RSpec.describe(::Auth) do
  include ::ActiveSupport::Testing::TimeHelpers

  describe '.owner?' do
    let(:session) { described_class.signed_in }

    before do
      freeze_time
      session
    end

    it 'is true for a session auth signed in' do
      expect(described_class.owner?(session)).to(be(true))
    end

    it 'is true a second before 14 days have passed (.:V11)' do
      travel(14.days - 1.second)
      expect(described_class.owner?(session)).to(be(true))
    end

    it 'is false 14 days after sign-in: the session expired (.:V11)' do
      travel(14.days)
      expect(described_class.owner?(session)).to(be(false))
    end

    it 'is false for an empty session' do
      expect(described_class.owner?({})).to(be(false))
    end

    it 'is false for a session without a sign-in time, as before expiry existed' do
      expect(described_class.owner?(described_class::SESSION_KEY => true)).to(be(false))
    end

    it 'is false for any value other than a sign-in time' do
      expect(described_class.owner?(described_class::SESSION_KEY => 'true')).to(be(false))
    end
  end

  describe '.signed_in' do
    it 'holds the sign-in time, Unix seconds, checked on the server (.:V11)' do
      freeze_time
      expect(described_class.signed_in).to(eq(described_class::SESSION_KEY => ::Time.current.to_i))
    end
  end

  # .:V11: CALENDEX_SECRET_KEY signs and encrypts the owner's session
  # cookie, so production refuses to boot without it.
  describe 'the production boot (.:V11)' do
    # Boots the app in production with that secret (nil: unset):
    # [output, status].
    def boot(secret)
      cmd = ['bin/rails', 'runner', 'print(:booted)']
      ::Open3.capture2e({ 'RAILS_ENV' => 'production', 'CALENDEX_SECRET_KEY' => secret }, *cmd, chdir: ::Rails.root)
    end

    it 'is refused without CALENDEX_SECRET_KEY' do
      output, status = boot(nil)
      expect([status.success?, output]).to(match([false, include('key not found: "CALENDEX_SECRET_KEY"')]))
    end

    it 'goes ahead with it' do
      output, status = boot('spec-secret')
      expect([status.success?, output]).to(match([true, include('booted')]))
    end
  end
end
