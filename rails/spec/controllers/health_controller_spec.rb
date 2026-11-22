# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

# GET /up (root §I): the bench waits on it before a run.
::RSpec.describe(::HealthController, type: :request) do
  describe 'GET /up' do
    it 'answers 200 when the database is reachable' do
      get '/up'

      expect(response).to(have_http_status(:ok))
    end

    it 'answers 503 when the database is not reachable' do
      allow(::ApplicationRecord).to(receive(:with_connection).and_raise(::ActiveRecord::ConnectionNotEstablished))

      get '/up'

      expect(response).to(have_http_status(:service_unavailable))
    end
  end
end
