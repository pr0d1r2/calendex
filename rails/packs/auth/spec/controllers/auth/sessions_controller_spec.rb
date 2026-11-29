# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

# /login, /login/:token (root §I, auth:V1, .:V9).
::RSpec.describe(::Auth::SessionsController, type: :request) do
  include ::ActiveJob::TestHelper
  include ::ActiveSupport::Testing::TimeHelpers

  let(:deliveries) { ::ActionMailer::Base.deliveries }

  before { deliveries.clear }

  # POSTs /login with that address and runs the job it enqueued.
  def ask(email)
    perform_enqueued_jobs { post('/login', params: { email: }) }
    response
  end

  describe 'GET /login' do
    it 'shows the email form' do
      get '/login'
      expect([response.status, response.body]).to(match([200, include('id="login-form"')]))
    end
  end

  describe 'POST /login' do
    it 'sends the owner back to /login with 303' do
      expect(ask('owner@example.com')).to(redirect_to('/login').and(have_http_status(:see_other)))
    end

    it 'answers any other address the same (.:V9)' do
      owner = ask('owner@example.com')
      owner_answer = [owner.status, owner.location, flash[:notice]]
      stranger = ask('stranger@example.com')
      expect([stranger.status, stranger.location, flash[:notice]]).to(eq(owner_answer))
    end

    it 'mails the owner a link' do
      ask('owner@example.com')
      expect(deliveries.map(&:to)).to(eq([['owner@example.com']]))
    end

    it 'mails no one for another address (.:V9)' do
      ask('stranger@example.com')
      expect(deliveries).to(be_empty)
    end

    it 'leaves the decision to the job, enqueued for every address' do
      expect { post('/login', params: { email: 'stranger@example.com' }) }
        .to(have_enqueued_job(::Auth::MagicLinkJob).with('stranger@example.com'))
    end

    it 'answers the same without an email field' do
      post '/login'
      expect(response).to(redirect_to('/login'))
    end

    it 'shows the sent notice on the page it redirects to' do
      ask('stranger@example.com')
      follow_redirect!
      expect(response.body).to(include('a sign-in link is on its way'))
    end
  end

  describe 'GET /login/:token' do
    let(:token) do
      ask('owner@example.com')
      deliveries.sole.body.to_s[%r{/login/([A-Za-z0-9_-]+)}, 1]
    end

    it 'signs the owner in, noting when, and sends them to /admin with 303 (.:V11)' do
      freeze_time
      get "/login/#{token}"
      expect([response.status, response.location, session[::Auth::SESSION_KEY]])
        .to(eq([303, 'http://www.example.com/admin', ::Time.current.to_i]))
    end

    it 'writes no magic-link token to the log (.:V9)' do
      link = token
      expect(logged { get("/login/#{link}") }).to(include('Started GET "[FILTERED]"').and(not_include(link)))
    end

    it 'works once (auth:V1)' do
      get "/login/#{token}"
      reset!
      get "/login/#{token}"
      expect([response.status, session[::Auth::SESSION_KEY]]).to(eq([410, nil]))
    end

    it 'refuses a link 15 minutes old' do
      freeze_time
      link = token
      travel(15.minutes)
      get "/login/#{link}"
      expect(response).to(have_http_status(:gone))
    end

    it 'refuses an unknown token with the form to ask again' do
      get '/login/nope'
      expect([response.status, response.body]).to(match([410, include('id="login-form"', 'Ask for a new one.')]))
    end
  end

  # What the Rails log got while the block ran.
  def logged
    ::Rails.logger.broadcast_to(sink = ::Logger.new(io = ::StringIO.new))
    yield
    io.string
  ensure
    ::Rails.logger.stop_broadcasting_to(sink)
  end

  # The hidden authenticity_token of the form on the page just shown.
  def form_token = response.body[/name="authenticity_token" value="([^"]+)"/, 1]

  # The page's session-wide token, `<meta name="csrf-token">`.
  def meta_token = response.body[/name="csrf-token" content="([^"]+)"/, 1]

  # Signs the owner in through the form and the mailed link, as a browser does.
  def sign_in
    get('/login')
    perform_enqueued_jobs { post('/login', params: { email: 'owner@example.com', authenticity_token: form_token }) }
    get("/login/#{deliveries.last.body.to_s[%r{/login/([A-Za-z0-9_-]+)}, 1]}")
  end

  describe 'POST /logout' do
    it 'ends the owner session and sends them to /login with 303' do
      sign_in
      post '/logout'
      expect([response.status, response.location, session[::Auth::SESSION_KEY]])
        .to(eq([303, 'http://www.example.com/login', nil]))
    end

    it 'answers the same without a session' do
      post '/logout'
      expect(response).to(redirect_to('/login'))
    end
  end

  # .:V11: the test environment turns forgery protection off; these turn
  # it back on, as in production.
  describe 'CSRF (auth:V2, .:V11)' do
    around do |example|
      ::ActionController::Base.allow_forgery_protection = true
      example.run
    ensure
      ::ActionController::Base.allow_forgery_protection = false
    end

    it 'refuses POST /logout without a token, keeping the session' do
      sign_in
      post '/logout'
      expect([response.status, session[::Auth::SESSION_KEY]]).to(match([403, be_an(::Integer)]))
    end

    it 'refuses POST /login without a token with 403, as every build (.:V11)' do
      post '/login', params: { email: 'owner@example.com' }
      expect(response).to(have_http_status(:forbidden))
    end

    it 'enqueues no mail for POST /login without a token' do
      expect { post('/login', params: { email: 'owner@example.com' }) }
        .not_to(have_enqueued_job)
    end

    it 'accepts POST /login with the form token' do
      get '/login'
      post '/login', params: { email: 'owner@example.com', authenticity_token: form_token }
      expect(response).to(have_http_status(:see_other))
    end

    it 'accepts POST /logout with the page meta token, as Turbo sends it' do
      sign_in
      get '/login'
      post '/logout', headers: { HTTP_X_CSRF_TOKEN: meta_token }
      expect([response.status, session[::Auth::SESSION_KEY]]).to(eq([303, nil]))
    end
  end
end
