# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../../support/google'

# The owner's Google tokens (calendar §I, .:V10).
::RSpec.describe(::Calendar::Credential) do
  include ::ActiveSupport::Testing::TimeHelpers

  let(:token) { ::JSON.parse(::CalendarSpec.fixture('token')) }

  it { is_expected.to(validate_presence_of(:refresh_token)) }
  it { is_expected.to(validate_presence_of(:access_token)) }
  it { is_expected.to(validate_presence_of(:expires_at)) }

  it 'stores the refresh token encrypted at rest (.:V10)' do
    create(:calendar_credential, refresh_token: '1//secret')
    raw = described_class.connection.select_value('SELECT refresh_token FROM calendar_credentials')
    expect([raw.include?('1//secret'), described_class.take.refresh_token]).to(eq([false, '1//secret']))
  end

  describe '.current' do
    it 'is nil while disconnected' do
      expect(described_class.current).to(be_nil)
    end

    it 'is the stored credential' do
      credential = create(:calendar_credential)
      expect(described_class.current).to(eq(credential))
    end
  end

  describe '.store!' do
    it 'keeps the tokens of a code exchange, expiring after expires_in' do
      freeze_time
      stored = described_class.store!(token)
      expect([stored.refresh_token, stored.access_token, stored.expires_at])
        .to(eq(['1//fake-refresh-token', 'ya29.fake-access-token', 3599.seconds.from_now]))
    end

    it 'raises Calendar::Error for a token without expires_in, storing nothing' do
      expect { described_class.store!(token.except('expires_in')) }
        .to(raise_error(::Calendar::Error, 'Google answered malformed data'))
    end

    it 'raises Calendar::Error for a token without an access token' do
      expect { described_class.store!(token.except('access_token')) }
        .to(raise_error(::Calendar::Error, 'Google answered malformed data'))
    end

    it 'replaces an earlier credential, so one row remains' do
      create(:calendar_credential, access_token: 'old')
      described_class.store!(token)
      expect(described_class.pluck(:access_token)).to(eq(['ya29.fake-access-token']))
    end
  end

  describe '#renew' do
    let(:credential) { create(:calendar_credential, access_token: 'expired', refresh_token: 'kept') }

    it 'takes the new access token and expiry' do
      freeze_time
      credential.renew(token)
      expect([credential.reload.access_token, credential.expires_at])
        .to(eq(['ya29.fake-access-token', 3599.seconds.from_now]))
    end

    it 'raises Calendar::Error for a non-numeric expires_in (.:V6)' do
      expect { credential.renew(token.merge(expires_in: 'soon').stringify_keys) }
        .to(raise_error(::Calendar::Error, 'Google answered malformed data'))
    end

    it 'raises Calendar::Error for a token without an access token' do
      expect { credential.renew(token.except('access_token')) }
        .to(raise_error(::Calendar::Error, 'Google answered malformed data'))
    end

    it 'takes a new refresh token when Google sends one' do
      credential.renew(token)
      expect(credential.reload.refresh_token).to(eq('1//fake-refresh-token'))
    end

    it 'keeps the refresh token when Google sends none' do
      credential.renew(token.except('refresh_token'))
      expect(credential.reload.refresh_token).to(eq('kept'))
    end
  end
end
