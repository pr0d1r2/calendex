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

  # Announces a booking event as booking does after its commit.
  def announce(event) = ::ActiveSupport::Notifications.instrument(::Booking::EVENTS[event], id: booking.id)

  # Moves the booking as booking's reschedule does (SEQUENCE + 1).
  def move(start_at) = booking.update!(start_at:, end_at: start_at + 30.minutes, sequence: booking.sequence + 1)

  # Cancels the booking as booking's cancel does.
  def cancel = booking.update!(cancelled_at: ::Time.current)

  describe '.schedule' do
    it 'queues the reminder at start - 24 h (.:V8)' do
      expect { described_class.schedule(booking.id) }
        .to(have_enqueued_job(::Reminder::ReminderJob).with(booking.id, 0).at(start - 24.hours))
    end

    it 'queues it for a booking made exactly 24 h before its start' do
      travel_to(start - 24.hours)
      expect { described_class.schedule(booking.id) }
        .to(have_enqueued_job(::Reminder::ReminderJob))
    end

    it 'queues nothing for a booking made less than 24 h before its start (reminder:V1)' do
      travel_to(start - 23.hours)
      expect { described_class.schedule(booking.id) }
        .not_to(have_enqueued_job)
    end

    it 'queues nothing for a cancelled booking (reminder:V1)' do
      cancel
      expect { described_class.schedule(booking.id) }
        .not_to(have_enqueued_job)
    end

    it 'queues nothing for no booking' do
      expect { described_class.schedule(0) }
        .not_to(have_enqueued_job)
    end
  end

  describe 'following booking events' do
    it 'schedules on booked' do
      expect { announce(:booked) }
        .to(have_enqueued_job(::Reminder::ReminderJob).at(start - 24.hours))
    end

    it 'schedules at the new start on rescheduled (reminder:V2)' do
      move(start + 1.day)
      expect { announce(:rescheduled) }
        .to(have_enqueued_job(::Reminder::ReminderJob).with(booking.id, 1).at(start))
    end

    it 'schedules nothing on cancelled' do
      cancel
      expect { announce(:cancelled) }
        .not_to(have_enqueued_job)
    end
  end

  describe 'end to end' do
    # Runs every queued reminder once both the old and new times are past.
    def run_due
      travel_to(start + 2.days)
      perform_enqueued_jobs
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
