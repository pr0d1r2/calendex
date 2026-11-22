# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

# Wall-clock ranges (availability:V1, availability:V2, .:V4), as the
# weekly rules and the date overrides both hold them.
::RSpec.describe(::Availability::TimeRange) do
  include ::ActiveSupport::Testing::TimeHelpers

  subject(:range) { build(:availability_rule) }

  # The column as PostgreSQL holds it, untouched by any Ruby zone.
  def stored(record, column) = record.class.where(id: record.id).pick(::Arel.sql("#{column}::text AS raw"))

  # Why that record is refused, for that attribute.
  def errors_of(record, attribute) = record.tap(&:validate).errors[attribute]

  it { is_expected.to(validate_presence_of(:start_time)) }
  it { is_expected.to(validate_presence_of(:end_time)) }

  describe 'start before end (availability:V1)' do
    it 'refuses an end before the start' do
      expect(build(:availability_rule, start_time: '17:00', end_time: '09:00')).not_to(be_valid)
    end

    it 'refuses an empty range' do
      expect(errors_of(build(:availability_rule, start_time: '09:00', end_time: '09:00'), :end_time))
        .to(include('must be after the start time'))
    end

    it 'is refused by the database too' do
      range.end_time = '08:00'
      expect { range.save!(validate: false) }
        .to(raise_error(::ActiveRecord::StatementInvalid))
    end

    it 'refuses a time that is not one' do
      expect(build(:availability_rule, start_time: '25:00')).not_to(be_valid)
    end
  end

  describe 'overlap' do
    before { create(:availability_rule, start_time: '09:00', end_time: '12:00') }

    it 'refuses a range overlapping a sibling' do
      expect(errors_of(build(:availability_rule, start_time: '11:00', end_time: '13:00'), :base))
        .to(include('overlaps another range'))
    end

    it 'refuses a range inside a sibling' do
      expect(build(:availability_rule, start_time: '10:00', end_time: '11:00')).not_to(be_valid)
    end

    it 'accepts a range that touches a sibling' do
      expect(build(:availability_rule, start_time: '12:00', end_time: '13:00')).to(be_valid)
    end

    it 'accepts the same hours on another weekday' do
      expect(build(:availability_rule, weekday: 2, start_time: '09:00', end_time: '12:00')).to(be_valid)
    end

    it 'lets a stored range be saved again' do
      expect(::Availability::AvailabilityRule.sole).to(be_valid)
    end
  end

  describe 'wall-clock storage (availability:V2, .:V4)' do
    it 'stores the time as typed whatever the app zone' do
      ::Time.use_zone('Pacific/Auckland') { range.save! }
      expect(stored(range, :start_time)).to(eq('09:00:00'))
    end

    it 'stores a time on the spring-forward night as typed (Europe/Warsaw, 2026-03-29)' do
      travel_to(::Time.find_zone('Europe/Warsaw').local(2026, 3, 29, 1)) do
        ::Time.use_zone('Europe/Warsaw') { range.update!(weekday: 0, start_time: '02:00', end_time: '03:00') }
      end
      expect([stored(range, :start_time), range.reload.start_clock]).to(eq(%w[02:00:00 02:00]))
    end

    it 'stores a time on the fall-back night as typed (Europe/Warsaw, 2026-10-25)' do
      override = build(:availability_date_override, date: '2026-10-25', start_time: '02:30', end_time: '03:30')
      ::Time.use_zone('Europe/Warsaw') { override.save! }
      expect([stored(override, :start_time), override.reload.end_clock]).to(eq(%w[02:30:00 03:30]))
    end
  end
end
