# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

::RSpec.describe(::Auth::MagicLinkJob) do
  let(:deliveries) { ::ActionMailer::Base.deliveries }

  before { deliveries.clear }

  it 'runs on its own queue (rails C4)' do
    expect(described_class.new.queue_name).to(eq('auth_magic_link'))
  end

  context 'with the owner address (auth:V1, .:V9)' do
    before { described_class.perform_now(' Owner@Example.com ') }

    it 'mails the owner, matching the address without case or spaces' do
      expect(deliveries.map(&:to)).to(eq([['owner@example.com']]))
    end

    it 'mails an absolute /login/:token link on the local server' do
      expect(deliveries.sole.body.to_s).to(match(%r{http://localhost:3101/login/[A-Za-z0-9_-]{43}}))
    end

    it 'mails the token whose digest it stored' do
      token = deliveries.sole.body.to_s[%r{/login/([A-Za-z0-9_-]+)}, 1]
      expect(::Auth::LoginToken.sole.token_sha256).to(eq(::Digest::SHA256.hexdigest(token)))
    end
  end

  context 'with any other address (auth:V1, .:V9)' do
    before { described_class.perform_now('stranger@example.com') }

    it 'sends no mail' do
      expect(deliveries).to(be_empty)
    end

    it 'issues no token' do
      expect(::Auth::LoginToken.count).to(eq(0))
    end
  end

  it 'sends nothing for a missing address' do
    described_class.perform_now(nil)
    expect(deliveries).to(be_empty)
  end
end
