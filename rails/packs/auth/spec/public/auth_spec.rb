# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'open3'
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
