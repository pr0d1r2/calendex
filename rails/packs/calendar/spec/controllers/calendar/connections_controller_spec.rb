# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../../support/google'

# /admin/calendar connect & disconnect, /oauth/callback (root §I,
# calendar:T1, calendar:V1, .:V10, .:V11).
::RSpec.describe(::Calendar::ConnectionsController) do
  let(:owner)     { { ::Auth::SESSION_KEY => true }                    }
  let(:issued)    { owner.merge(described_class::STATE_KEY => 'st-1')  }
  let(:token_url) { "#{::CalendarSpec::BASE}/token"                    }

  # The query of the redirect just answered, symbol keys.
  def redirect_query = ::Rack::Utils.parse_query(::URI.parse(response.location).query).symbolize_keys

  # GET /oauth/callback with that state, in a session that issued st-1.
  def callback(state, code: 'fake-code') = get(:create, params: { code:, state: }, session: issued)

  describe 'routes (root §I)' do
    it { expect(get: '/admin/calendar').to(route_to('calendar/connections#show')) }
    it { expect(get: '/admin/calendar/connect').to(route_to('calendar/connections#new')) }
    it { expect(post: '/admin/calendar/disconnect').to(route_to('calendar/connections#destroy')) }
    it { expect(get: '/oauth/callback').to(route_to('calendar/connections#create')) }
  end

  describe 'without the owner session (.:V11)' do
    it 'sends /admin/calendar to /login with 303' do
      get :show
      expect([response.status, response.location]).to(eq([303, 'http://test.host/login']))
    end

    it 'sends the callback to /login and stores nothing' do
      get :create, params: { code: 'fake-code', state: 'st-1' }
      expect([response.location, ::Calendar.connected?]).to(eq(['http://test.host/login', false]))
    end
  end

  describe 'GET /admin/calendar' do
    render_views

    it 'shows the page with the connect link while disconnected' do
      get :show, session: owner
      expect([response.status, response.body]).to(match([200, include('id="calendar-connect"')]))
    end

    it 'shows the disconnect form while connected' do
      create(:calendar_credential)
      get :show, session: owner
      expect(response.body).to(include('id="calendar-disconnect-form"'))
    end
  end

  describe 'GET /admin/calendar/connect' do
    before { get :new, session: owner }

    it 'redirects 302 to the fake authorize endpoint' do
      expect([response.status, response.location]).to(match([302, start_with("#{::CalendarSpec::BASE}/o/oauth2/v2/auth?")]))
    end

    it 'binds a random state of 256 bits to the session (.:V10)' do
      expect(redirect_query[:state]).to(eq(session[described_class::STATE_KEY]).and(match(/\A[\w-]{43}\z/)))
    end

    it 'asks a new state each time' do
      first = session[described_class::STATE_KEY]
      get :new, session: owner
      expect(session[described_class::STATE_KEY]).not_to(eq(first))
    end

    it 'sends no login hint unless asked' do
      expect(redirect_query).not_to(have_key(:login_hint))
    end
  end

  describe 'GET /admin/calendar/connect?login_hint=expired' do
    it 'passes the hint on, so the fake Google issues an expired token' do
      get :new, params: { login_hint: 'expired' }, session: owner
      expect(redirect_query[:login_hint]).to(eq('expired'))
    end
  end

  describe 'GET /oauth/callback' do
    before { stub_request(:post, token_url).to_return(::CalendarSpec.reply('token')) }

    it 'stores the exchanged tokens and answers 303 /admin/calendar' do
      callback('st-1')
      expect([response.status, response.location, ::Calendar::Credential.sole.refresh_token])
        .to(eq([303, 'http://test.host/admin/calendar', '1//fake-refresh-token']))
    end

    it 'says the calendar is connected' do
      callback('st-1')
      expect(flash[:notice]).to(eq('Google Calendar connected.'))
    end

    it 'uses the state up' do
      callback('st-1')
      expect(session[described_class::STATE_KEY]).to(be_nil)
    end

    it 'refuses another state with 400 and stores nothing (calendar:V1)' do
      callback('st-2')
      expect([response.status, ::Calendar.connected?]).to(eq([400, false]))
    end

    it 'never exchanges the code of another state (calendar:V1)' do
      callback('st-2')
      expect(a_request(:post, token_url)).not_to(have_been_made)
    end

    it 'refuses a state this session never issued' do
      get :create, params: { code: 'fake-code', state: '' }, session: owner
      expect([response.status, ::Calendar.connected?]).to(eq([400, false]))
    end

    it 'refuses a callback without a state' do
      get :create, params: { code: 'fake-code' }, session: issued
      expect(response).to(have_http_status(:bad_request))
    end

    it 'tells the owner why it refused' do
      callback('st-2')
      expect(flash[:alert]).to(include('did not start from this session'))
    end
  end

  describe 'GET /oauth/callback when Google refuses' do
    it 'stores nothing and says so, when the exchange fails' do
      stub_request(:post, token_url).to_return(status: 400, body: '{"error":"invalid_grant"}')
      callback('st-1')
      expect([response.location, flash[:alert], ::Calendar.connected?])
        .to(eq(['http://test.host/admin/calendar', 'Google did not connect the calendar. Try again.', false]))
    end

    it 'stores nothing when Google sends no refresh token' do
      stub_request(:post, token_url).to_return(status: 200, body: '{"access_token":"a","expires_in":3599}')
      callback('st-1')
      expect([response.status, ::Calendar.connected?]).to(eq([303, false]))
    end
  end

  describe 'POST /admin/calendar/disconnect' do
    let(:revoke) { stub_request(:post, "#{::CalendarSpec::BASE}/revoke").with(body: { token: '1//fake-refresh-token' }) }

    before { create(:calendar_credential) }

    it 'revokes the refresh token at Google' do
      revoke
      post :destroy, session: owner
      expect(revoke).to(have_been_requested)
    end

    it 'forgets the tokens and answers 303 /admin/calendar' do
      revoke
      post :destroy, session: owner
      expect([response.status, response.location, ::Calendar.connected?])
        .to(eq([303, 'http://test.host/admin/calendar', false]))
    end

    it 'forgets the tokens even when Google cannot revoke' do
      revoke.to_timeout
      post :destroy, session: owner
      expect([flash[:notice], ::Calendar.connected?]).to(eq(['Google Calendar disconnected.', false]))
    end

    it 'keeps the tokens without the owner session (.:V11)' do
      post :destroy
      expect(::Calendar.connected?).to(be(true))
    end
  end

  # .:V11: the test environment turns forgery protection off; this turns
  # it back on, as in production.
  describe 'POST /admin/calendar/disconnect without a CSRF token (.:V11)' do
    around do |example|
      ::ActionController::Base.allow_forgery_protection = true
      example.run
    ensure
      ::ActionController::Base.allow_forgery_protection = false
    end

    it 'is refused' do
      expect { post(:destroy, session: owner) }
        .to(raise_error(::ActionController::InvalidAuthenticityToken))
    end
  end

  describe 'POST /admin/calendar/disconnect while disconnected' do
    it 'asks Google nothing and answers 303' do
      post :destroy, session: owner
      expect(response).to(redirect_to('/admin/calendar'))
    end
  end
end
