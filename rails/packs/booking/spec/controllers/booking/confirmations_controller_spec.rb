# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../../support/booking'

# GET /b/:token (root §I, .:V9, booking:V4).
::RSpec.describe(::Booking::ConfirmationsController, type: :request) do
  include ::ActiveSupport::Testing::TimeHelpers

  let(:offering) { ::BookingSpec.seed                                                                             }
  let(:token)    { 'confirm-token'                                                                                }
  let!(:booking) { ::BookingSpec.book(offering, ::BookingSpec::FIRST, token:, meet_url: 'https://meet.example/x') }

  before { travel_to(::BookingSpec::NOW) }

  describe 'route (root §I)', type: :routing do
    it { expect(get: '/b/abc').to(route_to('booking/confirmations#show', token: 'abc')) }
  end

  it 'shows the booking with cancel and reschedule' do
    get "/b/#{token}"
    expect([response.status, response.body])
      .to(match([200, include('data-status="active"', 'id="cancel-form"', 'id="reschedule-link"', 'id="meet-link"')]))
  end

  it 'shows the time in the booker zone' do
    get "/b/#{token}"
    expect(response.body).to(include('Monday 7 December 2026, 09:00-09:30', '(Europe/Warsaw)'))
  end

  it 'shows a cancelled booking as cancelled, without actions' do
    booking.cancel(token)
    get "/b/#{token}"
    expect(response.body).to(include('data-status="cancelled"').and(not_include('cancel-form')))
  end

  it 'is 404 for an unknown token' do
    get '/b/not-a-real-token'
    expect([response.status, response.body]).to(match([404, include('id="problem"')]))
  end

  it 'is 410 once the booking started (booking:V4)' do
    travel_to(::BookingSpec::FIRST)
    get("/b/#{token}")
    expect(response).to(have_http_status(:gone))
  end
end
