# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# Bookings of the booking pack (booking §I). The exclusion constraint is the
# race guard of root V2: two active bookings whose padded ranges overlap
# cannot both commit, whatever the application checked before. PostgreSQL
# indexes only immutable expressions and `timestamptz - interval` is not, so
# times are UTC `timestamp` columns and the range is `tsrange` (booking B1).
class CreateBookings < ::ActiveRecord::Migration[8.1]
  # The bookings table, its token index and the V2 exclusion constraint.
  def change
    create_table('bookings', comment: 'Booked meetings of the booker pages (booking §I)') do |t|
      t.references('event_type', null: false, comment: 'Event type booked; no foreign key, see booking README')
      t.datetime('start_at', null: false, comment: 'Meeting start, UTC (.:V4)')
      t.datetime('end_at', null: false, comment: 'Meeting end, UTC, exclusive')
      t.interval('buffer_before', null: false, default: 'PT0S', comment: 'Event type buffer before, kept free')
      t.interval('buffer_after', null: false, default: 'PT0S', comment: 'Event type buffer after, kept free')
      t.string('name', null: false, comment: 'Booker name')
      t.string('email', null: false, comment: 'Booker email')
      t.jsonb('answers', null: false, default: {}, comment: 'Answers to the event type questions by key')
      t.string('tz', null: false, comment: 'Booker zone, Area/City, for pages and mail (.:V4)')
      t.string('token_sha256', null: false, comment: 'Hex SHA-256 of the booker token (.:V9)')
      t.string('google_event_id', comment: 'Google event id once inserted (.:V6)')
      t.string('meet_url', comment: 'Meet link of the Google event (.:V6)')
      t.datetime('cancelled_at', comment: 'When the booker cancelled; null while active')
      t.integer('sequence', null: false, default: 0, comment: '.ics SEQUENCE, +1 per reschedule (.:V7)')
      t.timestamps
      t.index('token_sha256', unique: true)
      t.check_constraint('start_at < end_at', name: 'bookings_start_before_end')
      t.check_constraint('sequence >= 0', name: 'bookings_sequence_not_negative')
      t.exclusion_constraint(
        'tsrange(start_at - buffer_before, end_at + buffer_after) WITH &&',
        using: :gist,
        where: '(cancelled_at IS NULL)',
        name: 'bookings_no_overlap'
      )
    end
  end
end
