# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

# The reminder pack's public API (reminder §I): one reminder at start - 24 h
# (.:V8), none for a cancelled or late-made booking (reminder:V1), moved on
# reschedule (reminder:V2). "Now" is Monday 30 November 2026, 08:00 UTC.
::RSpec.describe(::Reminder) do
  include ::ActiveJob::TestHelper
  include ::ActiveSupport::Testing::TimeHelpers

  let(:start)      { ::Time.utc(2026, 12, 7, 9)        }
  let(:booking)    { create(:booking, start_at: start) }
  let(:deliveries) { ::ActionMailer::Base.deliveries   }

  before do
    travel_to(::Time.utc(2026, 11, 30, 8))
    deliveries.clear
  end

  # Announces a booking event as booking does inside its write's
  # transaction, with the booking's SEQUENCE and start.
  def announce(event, sequence: booking.sequence, start_at: booking.start_at)
    ::ActiveSupport::Notifications.instrument(::Booking::EVENTS[event], id: booking.id, sequence:, start_at:)
  end

  # Moves the booking as booking's reschedule does (SEQUENCE + 1).
  def move(start_at) = booking.update!(start_at:, end_at: start_at + 30.minutes, sequence: booking.sequence + 1)

  # Cancels the booking as booking's cancel does.
  def cancel = booking.update!(cancelled_at: ::Time.current)

  describe '.schedule' do
    it 'queues the reminder at start - 24 h with the SEQUENCE and start (.:V8)' do
      expect { described_class.schedule(id: booking.id, sequence: 0, start_at: start) }
        .to(have_enqueued_job(::Reminder::ReminderJob).with(booking.id, 0, start).at(start - 24.hours))
    end

    it 'queues it for a booking made exactly 24 h before its start' do
      travel_to(start - 24.hours)
      expect { described_class.schedule(id: booking.id, sequence: 0, start_at: start) }
        .to(have_enqueued_job(::Reminder::ReminderJob))
    end

    it 'queues nothing for a booking made less than 24 h before its start (reminder:V1)' do
      travel_to(start - 23.hours)
      expect { described_class.schedule(id: booking.id, sequence: 0, start_at: start) }
        .not_to(have_enqueued_job)
    end
  end

  describe 'following booking events' do
    it 'schedules on booked' do
      expect { announce(:booked) }
        .to(have_enqueued_job(::Reminder::ReminderJob).at(start - 24.hours))
    end

    it 'schedules at the event\'s SEQUENCE and start, not a re-read of the row (.:V8)' do
      expect { announce(:rescheduled, sequence: 1, start_at: start + 1.day) }
        .to(have_enqueued_job(::Reminder::ReminderJob).with(booking.id, 1, start + 1.day).at(start))
    end

    it 'schedules nothing on cancelled' do
      cancel
      expect { announce(:cancelled) }
        .not_to(have_enqueued_job)
    end
  end

  describe 'end to end' do
    # Runs every queued reminder (the test adapter ignores their time) an
    # hour before the first start, which has not passed.
    def run_due
      travel_to(start - 1.hour)
      perform_enqueued_jobs
    end

    it 'mails nothing once the start has passed (.:V8)' do
      announce(:booked)
      travel_to(start + 1.minute)
      perform_enqueued_jobs
      expect(deliveries).to(be_empty)
    end

    it 'mails booker and owner once (.:V8)' do
      announce(:booked)
      run_due
      expect(deliveries.flat_map(&:to)).to(eq(['booker@example.com', 'owner@example.com']))
    end

    it 'mails once after a reschedule, the old reminder void (reminder:V2)' do
      announce(:booked)
      move(start + 1.day)
      announce(:rescheduled)
      run_due
      expect(deliveries.size).to(eq(2))
    end

    it 'mails nothing after a cancel (reminder:V1)' do
      announce(:booked)
      cancel
      announce(:cancelled)
      run_due
      expect(deliveries).to(be_empty)
    end
  end
end
