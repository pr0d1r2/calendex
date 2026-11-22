# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../../support/booking'

# GET / and GET /:slug?week&tz (root §I, .:V3, .:V4, .:V5).
::RSpec.describe(::Booking::EventTypesController, type: :request) do
  include ::ActiveSupport::Testing::TimeHelpers

  let!(:offering) { ::BookingSpec.seed }

  before { travel_to(::BookingSpec::NOW) }

  # The slot button ids of the page, as unix seconds strings.
  def slot_ids = response.body.scan(/id="slot-(\d+)"/).map(&:first)

  describe 'routes (root §I)', type: :routing do
    it { expect(get: '/').to(route_to('booking/event_types#index')) }
    it { expect(get: '/intro-30').to(route_to('booking/event_types#show', slug: 'intro-30')) }
    it { expect(get: '/Intro').not_to(be_routable) }
  end

  describe 'GET /' do
    it 'links each active event type' do
      get '/'
      expect([response.status, response.body]).to(match([200, include('href="/intro-30"')]))
    end

    it 'leaves inactive event types out' do
      create(:availability_event_type, slug: 'hidden', active: false)
      get '/'
      expect(response.body).not_to(include('/hidden'))
    end
  end

  describe 'GET /:slug' do
    it 'shows the 7 days of slots from week as slot-<unix> buttons' do
      get '/intro-30', params: { week: '2026-12-07', tz: 'Europe/Warsaw' }
      expect([response.status, slot_ids.size, slot_ids.first]).to(eq([200, 80, ::BookingSpec::FIRST_ID]))
    end

    it 'keeps the slot ids in another tz (.:V4)' do
      get '/intro-30', params: { week: '2026-12-07', tz: 'Europe/Warsaw' }
      warsaw = slot_ids
      get '/intro-30', params: { week: '2026-12-07', tz: 'UTC' }
      expect(slot_ids).to(eq(warsaw))
    end

    it 'shows the times in the tz' do
      get '/intro-30', params: { week: '2026-12-07', tz: 'UTC' }
      expect(response.body).to(include('>08:00</button>'))
    end

    it 'starts today in the owner zone without params' do
      get '/intro-30'
      expect(response.body).to(include('id="day-2026-11-30"', 'Times in Europe/Warsaw'))
    end

    it 'takes the owner zone for an unknown tz' do
      get '/intro-30', params: { tz: 'Mars/Olympus' }
      expect(response.body).to(include('Times in Europe/Warsaw'))
    end

    it 'leaves a booked slot out' do
      ::BookingSpec.book(offering, ::BookingSpec::FIRST)
      get '/intro-30', params: { week: '2026-12-07' }
      expect(slot_ids).not_to(include(::BookingSpec::FIRST_ID))
    end

    it 'is 404 for an unknown slug' do
      get '/nothing-here'
      expect([response.status, response.body]).to(match([404, include('id="problem"')]))
    end

    context 'when the fake Google fails (.:V5)' do
      before do
        create(:calendar_credential)
        stub_request(:post, ::BookingSpec::BUSY_URL).to_return(::BookingSpec.google('error-500', status: 500))
      end

      it 'shows the slots without Google busy, with a notice' do
        get '/intro-30', params: { week: '2026-12-07' }
        expect([response.status, slot_ids.size, response.body]).to(match([200, 80, include('id="google-notice"')]))
      end
    end
  end
end
