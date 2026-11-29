# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../../support/booking'

# GET and POST /b/:token/reschedule (root §I, .:V5, .:V7, booking:V1, V2).
::RSpec.describe(::Booking::ReschedulesController, type: :request) do
  include ::ActiveJob::TestHelper
  include ::ActiveSupport::Testing::TimeHelpers

  let(:offering) { ::BookingSpec.seed                             }
  let(:token)    { 'move-token'                                   }
  let(:first)    { ::BookingSpec::FIRST                           }
  let!(:booking) { ::BookingSpec.book(offering, first, token:)    }

  before { travel_to(::BookingSpec::NOW) }

  # POSTs the move to that start.
  def move(start_at) = post("/b/#{token}/reschedule", params: { start_at: start_at.iso8601 })

  describe 'routes (root §I)', type: :routing do
    it { expect(get: '/b/abc/reschedule').to(route_to('booking/reschedules#new', token: 'abc')) }
    it { expect(post: '/b/abc/reschedule').to(route_to('booking/reschedules#create', token: 'abc')) }
  end

  describe 'GET' do
    it 'shows the slot page, its own slot free, in the booking zone' do
      get "/b/#{token}/reschedule", params: { week: '2026-12-07' }
      expect([response.status, response.body])
        .to(match([200, include("slot-#{::BookingSpec::FIRST_ID}", 'id="reschedule-form"', 'Times in Europe/Warsaw')]))
    end

    it 'takes the tz param' do
      get "/b/#{token}/reschedule", params: { tz: 'UTC' }
      expect(response.body).to(include('Times in UTC'))
    end

    it 'sends a cancelled booking back to /b/:token' do
      booking.cancel(token)
      get "/b/#{token}/reschedule"
      expect([response.status, response.location]).to(eq([303, "http://www.example.com/b/#{token}"]))
    end

    it 'is 404 once the event type is gone' do
      ::BookingSpec.book(::BookingSpec.offering(id: 0), first + 1.day, token: 'orphan')
      get '/b/orphan/reschedule'
      expect(response).to(have_http_status(:not_found))
    end
  end

  describe 'POST' do
    it 'moves the booking: 303 /b/:token, SEQUENCE + 1 (.:V7)' do
      move(first + 2.hours)
      expect([response.status, booking.reload.start_at, booking.sequence]).to(eq([303, first + 2.hours, 1]))
    end

    it 'queues the reschedule notice with the token sealed (.:V7)' do
      move(first + 2.hours)
      sealed = satisfy { |value| ::BookingSpec.sealed?(value, token) }
      expect(::Booking::NoticeJob).to(have_been_enqueued.with(booking.id, 'reschedule', sealed))
    end

    it 'announces the move' do
      ids = []
      ::ActiveSupport::Notifications.subscribed(->(*, payload) { ids << payload[:id] }, 'rescheduled.booking') { move(first + 1.hour) }
      expect(ids).to(eq([booking.id]))
    end

    it 'is 409 for a taken slot (booking:V2)' do
      ::BookingSpec.book(offering, first + 2.hours)
      move(first + 2.hours)
      expect([response.status, booking.reload.start_at]).to(eq([409, first]))
    end

    it 'is 409, not 500, when the constraint refuses the move (booking:V1)' do
      ::BookingSpec.book(offering, first + 2.hours)
      allow(::Booking::Openings).to(receive(:new).and_return(instance_double(::Booking::Openings, free?: true)))
      move(first + 2.hours)
      expect(response).to(have_http_status(:conflict))
    end

    it 'is 409, not 500, when every try of the move deadlocks (40P01, booking B2)' do
      allow(::Booking::Booking).to(receive(:movable).and_raise(::ActiveRecord::Deadlocked, 'deadlock detected'))
      move(first + 2.hours)
      expect([response.status, booking.reload.start_at]).to(eq([409, first]))
    end

    it 'is 422 for a start that is not ISO 8601' do
      post "/b/#{token}/reschedule", params: { start_at: 'later' }
      expect([response.status, response.body]).to(match([422, include('not a valid time')]))
    end

    it 'sends a cancelled booking back without moving it' do
      booking.cancel(token)
      move(first + 2.hours)
      expect([response.status, booking.reload.start_at]).to(eq([303, first]))
    end

    # The request read the booking active; a cancel committed before its
    # move (.:V9, booking B5). Go answers the same (`move`, false).
    context 'when a cancel commits while the move runs' do
      before do
        allow(::Booking::Booking).to(receive(:with_token).and_return(booking))
        ::Booking::Booking.find(booking.id).update!(cancelled_at: ::BookingSpec::NOW)
      end

      it 'sends it back to /b/:token without moving it (.:V9)' do
        move(first + 2.hours)
        expect([response.status, ::Booking::Booking.find(booking.id).start_at]).to(eq([303, first]))
      end

      it 'queues and announces nothing' do
        ids = []
        ::ActiveSupport::Notifications.subscribed(->(*, payload) { ids << payload[:id] }, 'rescheduled.booking') { move(first + 2.hours) }
        expect([ids, enqueued_jobs]).to(eq([[], []]))
      end
    end

    context 'when the fake Google fails (.:V5)' do
      before do
        create(:calendar_credential)
        stub_request(:post, ::BookingSpec::BUSY_URL).to_return(::BookingSpec.google('error-500', status: 500))
      end

      it 'is 503 and moves nothing' do
        move(first + 2.hours)
        expect([response.status, booking.reload.start_at]).to(eq([503, first]))
      end
    end
  end
end
