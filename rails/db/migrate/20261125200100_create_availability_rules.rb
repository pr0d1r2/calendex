# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# Weekly availability of the availability pack (availability §I,
# availability:V1, availability:V2): wall-clock ranges in
# CALENDEX_TIME_ZONE, never converted to UTC (.:V4).
class CreateAvailabilityRules < ::ActiveRecord::Migration[8.1]
  # The availability_rules table and its range checks.
  def change
    create_table('availability_rules', comment: 'Weekly hours, wall-clock in CALENDEX_TIME_ZONE (.:V4)') do |t|
      t.integer('weekday', null: false, comment: '0 Sunday .. 6 Saturday')
      t.time('start_time', null: false, comment: 'Local wall-clock start, inclusive')
      t.time('end_time', null: false, comment: 'Local wall-clock end, exclusive')
      t.timestamps
      t.index(%w[weekday start_time])
      t.check_constraint('weekday BETWEEN 0 AND 6', name: 'availability_rules_weekday_range')
      t.check_constraint('start_time < end_time', name: 'availability_rules_start_before_end')
    end
  end
end
