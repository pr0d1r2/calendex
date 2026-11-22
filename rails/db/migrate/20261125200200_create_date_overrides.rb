# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# Date overrides of the availability pack (availability §I,
# availability:V1, availability:V2): on one local date, add hours to the
# weekly ones or remove hours from them, wall-clock in CALENDEX_TIME_ZONE.
class CreateDateOverrides < ::ActiveRecord::Migration[8.1]
  # The date_overrides table and its range and kind checks.
  def change
    create_table('date_overrides', comment: 'Hours added or removed on one date (.:V3, .:V4)') do |t|
      t.date('date', null: false, comment: 'Local date in CALENDEX_TIME_ZONE')
      t.time('start_time', null: false, comment: 'Local wall-clock start, inclusive')
      t.time('end_time', null: false, comment: 'Local wall-clock end, exclusive')
      t.string('kind', null: false, comment: 'add | remove')
      t.timestamps
      t.index(%w[date start_time])
      t.check_constraint("kind = 'add' OR kind = 'remove'", name: 'date_overrides_kind')
      t.check_constraint('start_time < end_time', name: 'date_overrides_start_before_end')
    end
  end
end
