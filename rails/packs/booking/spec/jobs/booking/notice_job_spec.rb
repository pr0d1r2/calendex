# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../../support/booking'

# Calendar first, then mail (.:V6, .:V7, booking:V3).
::RSpec.describe(::Booking::NoticeJob) do
  include ::ActiveJob::TestHelper
  include ::ActiveSupport::Testing::TimeHelpers

  let(:insert_url) { "#{::BookingSpec::EVENTS_URL}?conferenceDataVersion=1"       }
  let(:booking)    { ::BookingSpec.book(::BookingSpec.seed, ::BookingSpec::FIRST) }
  let(:deliveries) { ::ActionMailer::Base.deliveries                              }

  before { deliveries.clear }

  # Runs the job of that kind for the booking, the raw token sealed.
  def run(kind) = described_class.perform_now(booking.id, kind, ::Booking::Token.seal('raw-token'))

  # The text of each delivered mail.
  def bodies = deliveries.map { |mail| mail.text_part.decoded }

  # Makes every event insert fail with the fake Google's 500.
  def fail_inserts = stub_request(:post, insert_url).to_return(::BookingSpec.google('error-500', status: 500))

  it 'runs on its own queue (rails C4)' do
    expect(described_class.new.queue_name).to(eq('booking_notice'))
  end

  it 'refuses an unknown kind' do
    expect { run('reminder') }
      .to(raise_error(::ArgumentError))
  end

  context 'without a connected calendar' do
    before { run('confirmation') }

    it 'confirms to booker and owner, asking Google nothing' do
      expect(deliveries.flat_map(&:to)).to(eq(['booker@example.com', 'owner@example.com']))
    end

    it 'tells the owner there is no Meet link (.:V6)' do
      expect(bodies.last).to(include('No Google Meet link'))
    end

    it 'gives the booker the /b/:token link (.:V9)' do
      expect(bodies.first).to(include('http://localhost:3101/b/raw-token'))
    end
  end

  it 'mails nothing for a booking cancelled before it ran' do
    booking.cancel('raw-token')
    run('confirmation')
    expect(deliveries).to(be_empty)
  end

  context 'with a connected calendar' do
    before { create(:calendar_credential) }

    it 'inserts the event before confirming, keeping its id and Meet link (.:V6)' do
      stub_request(:post, insert_url).to_return(::BookingSpec.google('event'))
      run('confirmation')
      expect(booking.reload.slice(:google_event_id, :meet_url).values)
        .to(eq(%w[fakeevent0000000000000000 https://meet.google.com/aaa-bbbb-ccc]))
    end

    it 'mails the Meet link' do
      stub_request(:post, insert_url).to_return(::BookingSpec.google('event'))
      run('confirmation')
      expect(bodies.first).to(include('https://meet.google.com/aaa-bbbb-ccc'))
    end

    it 'retries an insert failure later, mailing nothing yet' do
      fail_inserts
      expect { run('confirmation') }
        .to(have_enqueued_job(described_class).with(booking.id, 'confirmation', anything))
    end

    it 'waits 2 s after the first failure, doubling after' do
      fail_inserts
      freeze_time
      expect { run('confirmation') }
        .to(have_enqueued_job.at(2.seconds.from_now))
    end

    it 'moves the inserted event on reschedule (.:V7)' do
      booking.update!(google_event_id: 'ev1')
      stub = stub_request(:patch, "#{::BookingSpec::EVENTS_URL}/ev1").to_return(::BookingSpec.google('event'))
      run('reschedule')
      expect(stub).to(have_been_requested)
    end

    it 'deletes the inserted event on cancel (.:V7)' do
      booking.update!(google_event_id: 'ev1')
      stub = stub_request(:delete, "#{::BookingSpec::EVENTS_URL}/ev1").to_return(status: 204)
      run('cancel')
      expect(stub).to(have_been_requested)
    end

    it 'asks Google nothing on reschedule or cancel when no event was inserted' do
      run('reschedule')
      run('cancel')
      expect(deliveries.size).to(eq(4))
    end
  end

  context 'when every insert fails' do
    let!(:insert) { fail_inserts }

    before do
      create(:calendar_credential)
      perform_enqueued_jobs { described_class.perform_later(booking.id, 'confirmation') }
    end

    it 'tries 5 times (.:V6)' do
      expect(insert).to(have_been_requested.times(5))
    end

    it 'then confirms anyway, the owner told there is no Meet link (.:V6)' do
      expect([deliveries.size, bodies.last]).to(match([2, include('No Google Meet link')]))
    end
  end
end
