# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../../support/booking'

# POST /b/:token/cancel (root §I, .:V7, .:V11).
::RSpec.describe(::Booking::CancellationsController, type: :request) do
  include ::ActiveJob::TestHelper
  include ::ActiveSupport::Testing::TimeHelpers

  let(:offering) { ::BookingSpec.seed                                         }
  let(:token)    { 'cancel-token'                                             }
  let!(:booking) { ::BookingSpec.book(offering, ::BookingSpec::FIRST, token:) }

  before { travel_to(::BookingSpec::NOW) }

  # POSTs the cancel.
  def cancel = post("/b/#{token}/cancel")

  describe 'route (root §I)', type: :routing do
    it { expect(post: '/b/abc/cancel').to(route_to('booking/cancellations#create', token: 'abc')) }
  end

  it 'cancels and answers 303 /b/:token' do
    cancel
    expect([response.status, response.location]).to(eq([303, "http://www.example.com/b/#{token}"]))
  end

  it 'stores when it was cancelled' do
    cancel
    expect(booking.reload.cancelled_at).to(eq(::BookingSpec::NOW))
  end

  it 'queues the cancel notice with the token sealed (.:V7)' do
    cancel
    sealed = satisfy { |value| ::BookingSpec.sealed?(value, token) }
    expect(::Booking::NoticeJob).to(have_been_enqueued.with(booking.id, 'cancel', sealed))
  end

  it 'announces the cancellation' do
    ids = []
    ::ActiveSupport::Notifications.subscribed(->(*, payload) { ids << payload[:id] }, 'cancelled.booking') { cancel }
    expect(ids).to(eq([booking.id]))
  end

  it 'changes nothing and queues nothing the second time' do
    cancel
    expect { cancel }
      .not_to(have_enqueued_job)
  end

  it 'is 410 once the booking started' do
    travel_to(::BookingSpec::FIRST)
    cancel
    expect([response.status, booking.reload.cancelled_at]).to(eq([410, nil]))
  end

  # .:V11: the test environment turns forgery protection off.
  describe 'CSRF (.:V11)' do
    around do |example|
      ::ActionController::Base.allow_forgery_protection = true
      example.run
    ensure
      ::ActionController::Base.allow_forgery_protection = false
    end

    it 'refuses a POST without a token with 403 and cancels nothing' do
      cancel
      expect([response.status, booking.reload.cancelled_at]).to(eq([403, nil]))
    end
  end
end
