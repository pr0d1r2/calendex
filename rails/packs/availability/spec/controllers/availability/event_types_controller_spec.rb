# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

# /admin/event_types CRUD (root §I, availability:T1, availability:V1, .:V11).
::RSpec.describe(::Availability::EventTypesController, type: :request) do
  let(:fields) { { name: 'Intro call', slug: 'intro-30', duration_min: '30', questions_text: "Topic *\nCompany" } }

  context 'without the owner session (.:V11)' do
    it 'sends GET /admin/event_types to /login' do
      get '/admin/event_types'
      expect([response.status, response.location]).to(eq([303, 'http://www.example.com/login']))
    end

    it 'creates nothing' do
      post '/admin/event_types', params: { event_type: fields }
      expect(::Availability::EventType.count).to(eq(0))
    end
  end

  context 'with the owner session' do
    before { allow(::Auth).to(receive(:owner?).and_return(true)) }

    let(:event_type) { create(:availability_event_type, name: 'Intro call', slug: 'intro-30') }

    it 'lists every event type, inactive too' do
      create(:availability_event_type, name: 'Hidden', active: false)
      get '/admin/event_types'
      expect([response.status, response.body])
        .to(match([200, include('id="event-types"', 'Hidden', 'id="logout-form"')]))
    end

    it 'shows the new form' do
      get '/admin/event_types/new'
      expect([response.status, response.body]).to(match([200, include('id="event-type-form"')]))
    end

    it 'creates one and goes back to the list with 303' do
      post '/admin/event_types', params: { event_type: fields }
      expect([response.status, response.location]).to(eq([303, 'http://www.example.com/admin/event_types']))
    end

    it 'stores what the form sent' do
      post '/admin/event_types', params: { event_type: fields }
      expect(::Availability::EventType.sole.questions_text).to(eq("Topic *\nCompany"))
    end

    it 'says it saved' do
      post '/admin/event_types', params: { event_type: fields }
      follow_redirect!
      expect(response.body).to(include('id="notice"', 'Event type saved.'))
    end

    it 'refuses an invalid one with 422 and the form again (availability:V1)' do
      post '/admin/event_types', params: { event_type: fields.merge(slug: 'Intro 30', duration_min: '4') }
      expect([response.status, response.body]).to(match([422, include('id="errors"', 'id="event-type-form"')]))
    end

    it 'refuses a slug already taken (availability:V1)' do
      event_type
      post '/admin/event_types', params: { event_type: fields }
      expect([response.status, ::Availability::EventType.count]).to(eq([422, 1]))
    end

    it 'answers 400 without the event_type fields' do
      post '/admin/event_types', params: { name: 'x' }
      expect(response).to(have_http_status(:bad_request))
    end

    it 'shows the edit form filled in' do
      get "/admin/event_types/#{event_type.id}/edit"
      expect([response.status, response.body]).to(match([200, include('value="intro-30"')]))
    end

    it 'updates one and goes back to the list with 303' do
      patch "/admin/event_types/#{event_type.id}", params: { event_type: { duration_min: '45', active: '0' } }
      expect([response.status, event_type.reload.duration_min, event_type.active]).to(eq([303, 45, false]))
    end

    it 'refuses an invalid update with 422, keeping the stored one' do
      patch "/admin/event_types/#{event_type.id}", params: { event_type: { duration_min: '481' } }
      expect([response.status, event_type.reload.duration_min]).to(eq([422, 30]))
    end

    it 'deletes one and goes back to the list with 303' do
      delete "/admin/event_types/#{event_type.id}"
      expect([response.status, ::Availability::EventType.count]).to(eq([303, 0]))
    end

    it 'answers 404 for an unknown one' do
      get '/admin/event_types/0/edit'
      expect(response).to(have_http_status(:not_found))
    end
  end
end
