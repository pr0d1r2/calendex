# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

# The reminder mail at start - 24 h (.:V8); a stale job sends nothing
# (reminder:V1, reminder:V2).
::RSpec.describe(::Reminder::ReminderJob) do
  let(:booking)    { create(:booking, start_at: ::Time.utc(2026, 12, 7, 9)) }
  let(:deliveries) { ::ActionMailer::Base.deliveries                        }

  before { deliveries.clear }

  it 'runs on its own queue (rails C4)' do
    expect(described_class.new.queue_name).to(eq('reminder'))
  end

  it 'mails the reminder to booker and owner (.:V8)' do
    described_class.perform_now(booking.id, 0)
    expect(deliveries.map { [it.to.sole, it.subject] })
      .to(match([['booker@example.com', start_with('Reminder')], ['owner@example.com', start_with('Reminder')]]))
  end

  it 'mails nothing for a booking cancelled since (reminder:V1)' do
    booking.update!(cancelled_at: ::Time.current)
    described_class.perform_now(booking.id, 0)
    expect(deliveries).to(be_empty)
  end

  it 'mails nothing for a booking rescheduled since (reminder:V2)' do
    booking.update!(sequence: 1)
    described_class.perform_now(booking.id, 0)
    expect(deliveries).to(be_empty)
  end

  it 'mails nothing for no booking' do
    described_class.perform_now(0, 0)
    expect(deliveries).to(be_empty)
  end
end
