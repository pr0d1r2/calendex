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

  it 'runs one notice job per booking at a time (.:V6)' do
    job = described_class.new(7, 'confirmation')
    expect([described_class.concurrency_limit, job.concurrency_key]).to(eq([1, 'Booking::NoticeJob/booking-notice-7']))
  end

  # Solid Queue, as production runs it, on the app's own connection
  # (booking README): the second job of a booking waits for the first.
  context 'when queued on Solid Queue' do
    # Runs the block with the job queued on Solid Queue, the test adapter
    # back after.
    def on_solid_queue
      previous = described_class.queue_adapter
      described_class.queue_adapter = :solid_queue
      yield
    ensure
      described_class.queue_adapter = previous
    end

    # The executions waiting and ready after two jobs of those bookings.
    def queue_two(first, second)
      on_solid_queue { [first, second].each { described_class.perform_later(it, 'confirmation') } }
      [::SolidQueue::BlockedExecution.count, ::SolidQueue::ReadyExecution.count]
    end

    it 'blocks the second job of one booking until the first is done' do
      expect(queue_two(booking.id, booking.id)).to(eq([1, 1]))
    end

    it 'runs jobs of two bookings side by side' do
      expect(queue_two(booking.id, booking.id + 1)).to(eq([0, 2]))
    end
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

    it 'inserts nothing again once an event id is stored: the insert was done (.:V6)' do
      booking.update!(google_event_id: 'ev1')
      run('confirmation')
      expect(deliveries.size).to(eq(2))
    end

    it 'leaves a cancelled booking\'s event to the cancel job on reschedule, mailing nothing (.:V6)' do
      booking.update!(google_event_id: 'ev1', cancelled_at: ::Time.current)
      run('reschedule')
      expect(deliveries).to(be_empty)
    end

    it 'forgets the event id once deleted (.:V6)' do
      booking.update!(google_event_id: 'ev1')
      stub_request(:delete, "#{::BookingSpec::EVENTS_URL}/ev1").to_return(status: 204)
      run('cancel')
      expect(booking.reload.google_event_id).to(be_nil)
    end

    it 'takes a gone event, 404 or 410, as deleted and mails the cancel (.:V6)' do
      booking.update!(google_event_id: 'ev1')
      stub_request(:delete, "#{::BookingSpec::EVENTS_URL}/ev1").to_return(status: 410)
      run('cancel')
      expect(deliveries.size).to(eq(2))
    end

    it 'asks Google nothing on reschedule or cancel when no event was inserted' do
      run('reschedule')
      run('cancel')
      expect(deliveries.size).to(eq(4))
    end
  end

  # The booker cancels while the insert is in flight: the event Google
  # made belongs to no active booking (.:V6).
  context 'when the booking is cancelled during the insert' do
    let!(:insert) { stub_request(:post, insert_url).to_return { cancel_and_reply } }

    before { create(:calendar_credential) }

    # The URL of the event the fixture insert makes.
    def event_url = "#{::BookingSpec::EVENTS_URL}/fakeevent0000000000000000"

    # Cancels the booking, then answers the insert with the event fixture.
    def cancel_and_reply = booking.update!(cancelled_at: ::Time.current) && ::BookingSpec.google('event')

    it 'deletes the event it inserted' do
      delete = stub_request(:delete, event_url).to_return(status: 204)
      run('confirmation')
      expect(delete).to(have_been_requested)
    end

    it 'stores no event id and mails nothing' do
      stub_request(:delete, event_url).to_return(status: 204)
      run('confirmation')
      expect([booking.reload.google_event_id, deliveries]).to(match([nil, be_empty]))
    end

    context 'when that delete fails once' do
      let!(:delete) { stub_request(:delete, event_url).to_return({ status: 500 }, { status: 204 }) }

      before { perform_enqueued_jobs { described_class.perform_later(booking.id, 'confirmation') } }

      it 'deletes it on the retry' do
        expect(delete).to(have_been_requested.twice)
      end

      it 'inserts no second event' do
        expect(insert).to(have_been_requested.once)
      end
    end
  end

  # SMTP fails for the owner's copy once, after the event was inserted and
  # the booker mailed: the retry sends only what is left (.:V6).
  context 'when the mail fails after the insert' do
    let!(:insert) { stub_request(:post, insert_url).to_return(::BookingSpec.google('event')) }

    before do
      create(:calendar_credential)
      owner_tries = 0
      allow(::Mailing).to(
        receive(:deliver).and_wrap_original do |deliver, kind, mail, to: %i[booker owner]|
          raise(::Net::SMTPServerBusy, '421') if to.include?(:owner) && (owner_tries += 1) == 1

          deliver.call(kind, mail, to:)
        end
      )
      perform_enqueued_jobs { described_class.perform_later(booking.id, 'confirmation') }
    end

    it 'inserts the event once' do
      expect(insert).to(have_been_requested.once)
    end

    it 'mails booker and owner once each' do
      expect(deliveries.flat_map(&:to)).to(eq(['booker@example.com', 'owner@example.com']))
    end
  end

  context 'when every insert answers a malformed event' do
    before do
      create(:calendar_credential)
      stub_request(:post, insert_url).to_return(status: 200, body: '{"id":5}')
      perform_enqueued_jobs { described_class.perform_later(booking.id, 'confirmation') }
    end

    it 'confirms anyway after the last try, without a Meet link (.:V6)' do
      expect([deliveries.size, bodies.last]).to(match([2, include('No Google Meet link')]))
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
