# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

# /admin/availability (root §I, availability:T2, .:V11).
::RSpec.describe(::Availability::RulesController, type: :request) do
  let(:monday) { { weekday: '1', start_time: '09:00', end_time: '17:00' } }

  context 'without the owner session (.:V11)' do
    it 'sends GET /admin/availability to /login' do
      get '/admin/availability'
      expect([response.status, response.location]).to(eq([303, 'http://www.example.com/login']))
    end

    it 'adds nothing' do
      post '/admin/availability', params: { rule: monday }
      expect(::Availability::AvailabilityRule.count).to(eq(0))
    end
  end

  context 'with the owner session' do
    before { allow(::Auth).to(receive(:owner?).and_return(true)) }

    it 'shows the weekly ranges and the form' do
      create(:availability_rule)
      get '/admin/availability'
      expect([response.status, response.body]).to(match([200, include('Monday', '09:00-17:00', 'id="rule-form"')]))
    end

    it 'adds a range and goes back to the page with 303' do
      post '/admin/availability', params: { rule: monday }
      expect([response.status, response.location]).to(eq([303, 'http://www.example.com/admin/availability']))
    end

    it 'stores the range as typed, wall-clock (availability:V2)' do
      post '/admin/availability', params: { rule: monday }
      expect(::Availability::AvailabilityRule.sole.to_weekly.to_h.values).to(eq([1, '09:00', '17:00']))
    end

    it 'says it saved' do
      post '/admin/availability', params: { rule: monday }
      follow_redirect!
      expect(response.body).to(include('id="notice"', 'Saved.'))
    end

    it 'refuses an end before the start with 422 and the page again (availability:V1)' do
      post '/admin/availability', params: { rule: monday.merge(end_time: '08:00') }
      expect([response.status, response.body]).to(match([422, include('id="errors"', 'id="rules"')]))
    end

    it 'refuses an overlapping range' do
      create(:availability_rule)
      post '/admin/availability', params: { rule: monday.merge(start_time: '16:00', end_time: '18:00') }
      expect([response.status, ::Availability::AvailabilityRule.count]).to(eq([422, 1]))
    end

    it 'deletes a range and goes back to the page with 303' do
      delete "/admin/availability/#{create(:availability_rule).id}"
      expect([response.status, ::Availability::AvailabilityRule.count]).to(eq([303, 0]))
    end

    it 'answers 404 for an unknown range' do
      delete '/admin/availability/0'
      expect(response).to(have_http_status(:not_found))
    end
  end
end
