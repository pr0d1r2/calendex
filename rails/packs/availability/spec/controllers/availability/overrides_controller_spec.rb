# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

# /admin/overrides (root §I, availability:T2, .:V3, .:V11).
::RSpec.describe(::Availability::OverridesController, type: :request) do
  let(:christmas_eve) { { date: '2026-12-24', start_time: '12:00', end_time: '17:00', kind: 'remove' } }

  context 'without the owner session (.:V11)' do
    it 'sends GET /admin/overrides to /login' do
      get '/admin/overrides'
      expect([response.status, response.location]).to(eq([303, 'http://www.example.com/login']))
    end

    it 'adds nothing' do
      post '/admin/overrides', params: { override: christmas_eve }
      expect(::Availability::DateOverride.count).to(eq(0))
    end
  end

  context 'with the owner session' do
    before { allow(::Auth).to(receive(:owner?).and_return(true)) }

    it 'shows the overrides and the form' do
      create(:availability_date_override)
      get '/admin/overrides'
      expect([response.status, response.body]).to(match([200, include('December 24, 2026', 'id="override-form"')]))
    end

    it 'adds an override and goes back to the page with 303' do
      post '/admin/overrides', params: { override: christmas_eve }
      expect([response.status, response.location]).to(eq([303, 'http://www.example.com/admin/overrides']))
    end

    it 'stores the override as typed, wall-clock (availability:V2)' do
      post '/admin/overrides', params: { override: christmas_eve }
      expect(::Availability::DateOverride.sole.to_override.to_h.values)
        .to(eq([::Date.new(2026, 12, 24), '12:00', '17:00', :remove]))
    end

    it 'refuses another kind with 422 and the page again' do
      post '/admin/overrides', params: { override: christmas_eve.merge(kind: 'block') }
      expect([response.status, response.body]).to(match([422, include('id="errors"', 'id="overrides"')]))
    end

    it 'deletes an override and goes back to the page with 303' do
      delete "/admin/overrides/#{create(:availability_date_override).id}"
      expect([response.status, ::Availability::DateOverride.count]).to(eq([303, 0]))
    end
  end
end
