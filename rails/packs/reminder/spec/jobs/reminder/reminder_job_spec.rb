# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

# The reminder mail at start - 24 h (.:V8); a stale job sends nothing
# (reminder:V1, reminder:V2).
::RSpec.describe(::Reminder::ReminderJob) do
  include ::ActiveSupport::Testing::TimeHelpers

  let(:start)      { ::Time.utc(2026, 12, 7, 9)        }
  let(:booking)    { create(:booking, start_at: start) }
  let(:deliveries) { ::ActionMailer::Base.deliveries   }

  before do
    travel_to(::Time.utc(2026, 12, 6, 9))
    deliveries.clear
  end

  it 'runs on its own queue (rails C4)' do
    expect(described_class.new.queue_name).to(eq('reminder'))
  end

  it 'is queued in the caller\'s transaction, never deferred to its commit (.:V8)' do
    expect(described_class.enqueue_after_transaction_commit).to(be(false))
  end

  it 'mails nothing once the start has passed (.:V8)' do
    travel_to(start)
    described_class.perform_now(booking.id, 0, start)
    expect(deliveries).to(be_empty)
  end

  it 'mails the reminder to booker and owner (.:V8)' do
    described_class.perform_now(booking.id, 0, start)
    expect(deliveries.map { [it.to.sole, it.subject] })
      .to(match([['booker@example.com', start_with('Reminder')], ['owner@example.com', start_with('Reminder')]]))
  end

  it 'mails nothing for a booking cancelled since (reminder:V1)' do
    booking.update!(cancelled_at: ::Time.current)
    described_class.perform_now(booking.id, 0, start)
    expect(deliveries).to(be_empty)
  end

  it 'mails nothing for a booking rescheduled since (reminder:V2)' do
    booking.update!(sequence: 1)
    described_class.perform_now(booking.id, 0, start)
    expect(deliveries).to(be_empty)
  end

  it 'mails nothing for no booking' do
    described_class.perform_now(0, 0, start)
    expect(deliveries).to(be_empty)
  end
end
