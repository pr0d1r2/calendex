# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../../../support/booking'

# GET /admin, the owner's bookings list (root §I, booking:T4, .:V11).
::RSpec.describe(::Booking::Admin::BookingsController, type: :request) do
  include ::ActiveJob::TestHelper
  include ::ActiveSupport::Testing::TimeHelpers

  let(:offering) { ::BookingSpec.seed }

  before { travel_to(::BookingSpec::NOW) }

  # Signs the owner in the way the owner does: the mailed magic link.
  def sign_in
    perform_enqueued_jobs { post('/login', params: { email: 'owner@example.com' }) }
    get(::ActionMailer::Base.deliveries.last.body.to_s[%r{/login/[\w-]+}])
  end

  describe 'route (root §I)', type: :routing do
    it { expect(get: '/admin').to(route_to('booking/admin/bookings#index')) }
  end

  it 'sends a visitor without the owner session to /login with 303 (.:V11)' do
    get '/admin'
    expect([response.status, response.location]).to(eq([303, 'http://www.example.com/login']))
  end

  context 'with the owner session' do
    before { sign_in }

    it 'lists the bookings from today on, the sign-out form with them' do
      booking = ::BookingSpec.book(offering, ::BookingSpec::FIRST)
      get '/admin'
      expect([response.status, response.body]).to(match([200, include("id=\"booking-#{booking.id}\"", 'Intro call')]))
    end

    it 'has the sign-out form' do
      get '/admin'
      expect(response.body).to(include('id="logout-form"'))
    end

    it 'marks cancelled bookings' do
      ::BookingSpec.book(offering, ::BookingSpec::FIRST, cancelled_at: ::Time.current)
      get '/admin'
      expect(response.body).to(include('Cancelled'))
    end

    it 'leaves out bookings that ended before today' do
      past = ::BookingSpec.book(offering, ::BookingSpec::NOW - 2.days)
      get '/admin'
      expect(response.body).not_to(include("booking-#{past.id}"))
    end

    # "Today" is the owner's date in CALENDEX_TIME_ZONE (Europe/Warsaw,
    # UTC+1 here), not the UTC one (.:V4).
    it 'leaves out a booking that ended before the owner\'s today, though on the UTC one' do
      travel_to(::Time.utc(2026, 11, 30, 23, 30))
      past = ::BookingSpec.book(offering, ::Time.utc(2026, 11, 30, 22))
      get '/admin'
      expect(response.body).not_to(include("booking-#{past.id}"))
    end

    it 'lists a booking that ends on the owner\'s today, though before the UTC one' do
      travel_to(::Time.utc(2026, 11, 30, 0, 30))
      early = ::BookingSpec.book(offering, ::Time.utc(2026, 11, 29, 23))
      get '/admin'
      expect(response.body).to(include("booking-#{early.id}"))
    end

    it 'names a booking whose event type is gone by the fallback' do
      ::BookingSpec.book(::BookingSpec.offering(id: 0), ::BookingSpec::FIRST)
      get '/admin'
      expect(response.body).to(include('Meeting'))
    end

    it 'says when there are none' do
      get '/admin'
      expect(response.body).to(include('id="no-bookings"'))
    end
  end
end
