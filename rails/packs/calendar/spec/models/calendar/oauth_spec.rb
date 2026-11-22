# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../../support/google'

# Google OAuth for the owner (root §I connect & callback, .:V10).
::RSpec.describe(::Calendar::Oauth) do
  let(:token_url) { "#{::CalendarSpec::BASE}/token"               }
  let(:token)     { ::JSON.parse(::CalendarSpec.fixture('token')) }

  # The query of an authorize URL, symbol keys.
  def query(url) = ::Rack::Utils.parse_query(::URI.parse(url).query).symbolize_keys

  # Stubs the token endpoint for a grant with these fields, plus the client's.
  def grant(fields)
    client = { client_id: 'calendex-local', client_secret: 'calendex-local-secret' }
    stub_request(:post, token_url).with(body: client.merge(fields)).to_return(::CalendarSpec.reply('token'))
  end

  describe '.authorize_url' do
    it 'points at the fake authorize endpoint' do
      expect(described_class.authorize_url('s')).to(start_with("#{::CalendarSpec::BASE}/o/oauth2/v2/auth?"))
    end

    it 'asks for offline calendar access with this server as redirect' do
      mine = { client_id: 'calendex-local', redirect_uri: 'http://localhost:3101/oauth/callback', state: 'st/1' }
      expect(query(described_class.authorize_url('st/1'))).to(eq(described_class::AUTHORIZE.merge(mine)))
    end

    it 'passes a login hint on' do
      expect(query(described_class.authorize_url('s', 'expired'))).to(include(login_hint: 'expired'))
    end
  end

  describe '.exchange' do
    it 'trades the code for the token fixture' do
      grant(grant_type: 'authorization_code', code: 'fake-code', redirect_uri: 'http://localhost:3101/oauth/callback')
      expect(described_class.exchange('fake-code')).to(eq(token))
    end

    it 'raises Calendar::Error for a refused code' do
      stub_request(:post, token_url).to_return(status: 400, body: '{"error":"invalid_grant"}')
      expect { described_class.exchange('bad') }
        .to(raise_error(::Calendar::Error, 'Google answered 400'))
    end
  end

  describe '.refresh' do
    it 'trades the refresh token for a fresh access token (calendar:V2)' do
      grant(grant_type: 'refresh_token', refresh_token: '1//r')
      expect(described_class.refresh('1//r')).to(eq(token))
    end
  end

  describe '.revoke' do
    it 'posts the token to /revoke' do
      revoke = stub_request(:post, "#{::CalendarSpec::BASE}/revoke").with(body: { token: '1//r' })
      described_class.revoke('1//r')
      expect(revoke).to(have_been_requested)
    end
  end
end
