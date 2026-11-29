# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../../support/booking'

# POST /:slug/bookings (root §I, .:V2, .:V5, .:V6, .:V9, booking:V1, V2).
::RSpec.describe(::Booking::BookingsController, type: :request) do
  include ::ActiveJob::TestHelper
  include ::ActiveSupport::Testing::TimeHelpers

  let(:start)  { ::BookingSpec::FIRST                                                                    }
  let(:fields) { { start_at: start.iso8601, tz: 'Europe/Warsaw', name: 'Ada', email: 'ada@example.com' } }

  # POSTs the booking fields with those changes.
  def book(**changes) = post('/intro-30/bookings', params: fields.merge(changes))

  # The raw token of the 303 Location.
  def token = response.location[%r{/b/([^/]+)\z}, 1]

  describe 'route (root §I)', type: :routing do
    it { expect(post: '/intro-30/bookings').to(route_to('booking/bookings#create', slug: 'intro-30')) }
  end

  context 'with the spec world' do
    let!(:offering) { ::BookingSpec.seed }

    before { travel_to(::BookingSpec::NOW) }

    it 'books a free slot: 303 /b/:token' do
      book
      expect([response.status, response.location]).to(match([303, %r{\Ahttp://www.example.com/b/[\w-]{43}\z}]))
    end

    it 'stores only the SHA-256 of the token (.:V9)' do
      book
      expect(::Booking::Booking.sole.token_sha256).to(eq(::Digest::SHA256.hexdigest(token)))
    end

    it 'queues the confirmation with the booking, the token sealed (.:V6)' do
      book
      sealed = satisfy { |value| ::BookingSpec.sealed?(value, token) }
      expect(::Booking::NoticeJob).to(have_been_enqueued.with(::Booking::Booking.sole.id, 'confirmation', sealed))
    end

    it 'writes no token to the log: request line and redirect filtered (.:V9)' do
      raw = nil
      log = ::BookingSpec.logged { book && get("/b/#{raw = token}") }
      expect(log).to(include('[FILTERED]').and(not_include(raw)))
    end

    it 'announces the booking' do
      ids = []
      ::ActiveSupport::Notifications.subscribed(->(*, payload) { ids << payload[:id] }, 'booked.booking') { book }
      expect(ids).to(eq([::Booking::Booking.sole.id]))
    end

    it 'is 422 for an invalid email, booking nothing' do
      book(email: 'not-an-email')
      expect([response.status, response.body, ::Booking::Booking.count]).to(match([422, include('id="errors"'), 0]))
    end

    it 'is 422 for an unknown tz, showing the owner zone' do
      book(tz: 'Mars/Olympus')
      expect([response.status, response.body]).to(match([422, include('Times in Europe/Warsaw')]))
    end

    context 'with a required question' do
      let!(:offering) { ::BookingSpec.seed(questions: [{ key: 'topic', label: 'Topic', required: true }]) }

      it 'is 422 without the answer' do
        book
        expect([response.status, response.body]).to(match([422, include('Topic needs an answer')]))
      end

      it 'keeps the answer given' do
        book(answers: { topic: 'Plans' })
        expect(::Booking::Booking.sole.answers.symbolize_keys).to(eq(topic: 'Plans'))
      end
    end

    it 'is 409 for a taken slot (booking:V2)' do
      ::BookingSpec.book(offering, start)
      book
      expect([response.status, response.body]).to(match([409, include('no longer free')]))
    end

    it 'is 409 off the grid' do
      book(start_at: (start + 10.minutes).iso8601)
      expect(response).to(have_http_status(:conflict))
    end

    it 'is 409, not 500, when the constraint refuses the insert (booking:V1)' do
      ::BookingSpec.book(offering, start)
      allow(::Booking::Openings).to(receive(:new).and_return(instance_double(::Booking::Openings, free?: true)))
      book
      expect(response).to(have_http_status(:conflict))
    end

    it 'queues no notice when the constraint refuses the insert (.:V6)' do
      ::BookingSpec.book(offering, start)
      allow(::Booking::Openings).to(receive(:new).and_return(instance_double(::Booking::Openings, free?: true)))
      book
      expect(enqueued_jobs).to(eq([]))
    end

    it 'is 409, not 500, when every try of the insert deadlocks (40P01, booking B2)' do
      allow(::Booking::Booking).to(receive(:create!).and_raise(::ActiveRecord::Deadlocked, 'deadlock detected'))
      book
      expect([response.status, response.body]).to(match([409, include('no longer free')]))
    end

    it 'tries a deadlocked insert 3 times (booking B2)' do
      allow(::Booking::Booking).to(receive(:create!).and_raise(::ActiveRecord::Deadlocked, 'deadlock detected'))
      book
      expect(::Booking::Booking).to(have_received(:create!).exactly(3).times)
    end

    it 'is 404 for an unknown slug' do
      post '/nothing-here/bookings', params: fields
      expect(response).to(have_http_status(:not_found))
    end

    context 'when the fake Google fails (.:V5)' do
      before do
        create(:calendar_credential)
        stub_request(:post, ::BookingSpec::BUSY_URL).to_return(::BookingSpec.google('error-500', status: 500))
      end

      it 'is 503 and books nothing' do
        book
        expect([response.status, ::Booking::Booking.count]).to(eq([503, 0]))
      end
    end

    # .:V11: the test environment turns forgery protection off.
    describe 'CSRF (.:V11)' do
      around do |example|
        ::ActionController::Base.allow_forgery_protection = true
        example.run
      ensure
        ::ActionController::Base.allow_forgery_protection = false
      end

      it 'refuses a POST without a token with 403 and books nothing' do
        book
        expect([response.status, ::Booking::Booking.count]).to(eq([403, 0]))
      end
    end
  end

  # .:V2 for real: 50 concurrent POSTs, each on its own thread and database
  # connection, committing, against PostgreSQL's exclusion constraint.
  describe '50 concurrent POSTs for one slot (.:V2)', :race do
    self.use_transactional_tests = false

    let(:start) { ::Time.current.next_week(:monday).in_time_zone('Europe/Warsaw').change(hour: 10).utc }

    # Nothing rolls back: start from, and leave, empty tables, even after a
    # run killed mid-example left rows behind.
    before do
      empty
      ::BookingSpec.seed
    end

    after { empty }

    # Empties the tables this example commits to.
    def empty = ::ApplicationRecord.connection.truncate_tables('bookings', 'event_types', 'availability_rules')

    # One booker's thread: waits at the gate, then POSTs; its status.
    def racer(gate, number)
      params = fields.merge(email: "racer-#{number}@example.com")
      session = ::ActionDispatch::Integration::Session.new(::Rails.application)
      ::Thread.new { gate.wait && session.post('/intro-30/bookings', params:) }
    end

    # The 50 statuses, all released at once.
    def statuses
      gate = ::Concurrent::CountDownLatch.new(1)
      threads = ::Array.new(50) { |number| racer(gate, number) }
      gate.count_down
      threads.map(&:value)
    end

    it 'answers exactly one 303 and 49 409, never 500' do
      expect([statuses.tally, ::Booking::Booking.count]).to(eq([{ 303 => 1, 409 => 49 }, 1]))
    end
  end
end
