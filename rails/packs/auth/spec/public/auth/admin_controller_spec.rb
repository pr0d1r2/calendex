# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

# The admin guard every /admin/* controller inherits (auth:V2, .:V11).
::RSpec.describe(::Auth::AdminController, type: :controller) do
  controller(described_class) do
    # A page behind the guard.
    def index = head(:ok)

    # A state change behind the guard.
    def create = head(:no_content)
  end

  it 'sends a request without a session to /login with 303' do
    get :index
    expect([response.status, response.location]).to(eq([303, 'http://test.host/login']))
  end

  it 'runs no action without a session' do
    post :create
    expect(response).to(redirect_to('/login'))
  end

  it 'refuses a session that is not the owner one' do
    get :index, session: { ::Auth::SESSION_KEY => 'yes' }
    expect(response).to(redirect_to('/login'))
  end

  it 'serves the owner session' do
    get :index, session: ::Auth.signed_in
    expect(response).to(have_http_status(:ok))
  end

  it 'sends a session signed in 14 days ago to /login (.:V11)' do
    get :index, session: ::Auth.signed_in(14.days.ago)
    expect(response).to(redirect_to('/login'))
  end
end
