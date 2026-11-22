# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# Event types of the availability pack (availability §I, availability:V1):
# what the owner offers, how long, with which buffers, notice and horizon.
class CreateEventTypes < ::ActiveRecord::Migration[8.1]
  # The event_types table, its slug index and its range checks.
  def change
    create_table('event_types', comment: 'What the owner offers to book (availability §I)') do |t|
      t.string('slug', null: false, comment: 'Booker path /:slug, [a-z0-9-]+, unique')
      t.string('name', null: false, comment: 'Title shown to the booker')
      t.integer('duration_min', null: false, comment: 'Meeting length in minutes, 5..480')
      t.integer('buffer_before_min', null: false, default: 0, comment: 'Free minutes kept before')
      t.integer('buffer_after_min', null: false, default: 0, comment: 'Free minutes kept after')
      t.integer('min_notice_min', null: false, default: 0, comment: 'Earliest start, minutes from now')
      t.integer('horizon_days', null: false, default: 60, comment: 'Latest start, days from today')
      t.jsonb('questions', null: false, default: [], comment: 'Booker questions: [{key, label, required}]')
      t.boolean('active', null: false, default: true, comment: 'Listed on / and bookable')
      t.timestamps
      t.index('slug', unique: true)
      t.check_constraint("slug ~ '^[a-z0-9-]+$'", name: 'event_types_slug_format')
      t.check_constraint('duration_min BETWEEN 5 AND 480', name: 'event_types_duration_range')
      t.check_constraint(
        'buffer_before_min >= 0 AND buffer_after_min >= 0 AND min_notice_min >= 0',
        name: 'event_types_minutes_not_negative'
      )
      t.check_constraint('horizon_days >= 1', name: 'event_types_horizon_positive')
    end
  end
end
