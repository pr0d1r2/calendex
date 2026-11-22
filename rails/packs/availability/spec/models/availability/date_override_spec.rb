# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

# availability §I `date_overrides`, .:V3.
::RSpec.describe(::Availability::DateOverride) do
  subject(:override) { build(:availability_date_override) }

  it { is_expected.to(validate_presence_of(:date)) }
  it { is_expected.to(validate_presence_of(:kind)) }
  it { is_expected.to(validate_inclusion_of(:kind).in_array(%w[add remove])) }

  it 'is refused by the database for another kind' do
    override.kind = 'block'
    expect { override.save!(validate: false) }
      .to(raise_error(::ActiveRecord::StatementInvalid))
  end

  describe 'overlap' do
    before { create(:availability_date_override, kind: 'add', start_time: '09:00', end_time: '12:00') }

    it 'refuses overlapping hours of the same kind on the same date' do
      expect(build(:availability_date_override, kind: 'add', start_time: '11:00', end_time: '13:00')).not_to(be_valid)
    end

    it 'accepts hours removed over hours added' do
      expect(build(:availability_date_override, kind: 'remove', start_time: '11:00', end_time: '13:00')).to(be_valid)
    end

    it 'accepts the same hours on another date' do
      expect(build(:availability_date_override, kind: 'add', date: '2026-12-25')).to(be_valid)
    end
  end

  describe '.listed' do
    it 'orders by date, then start' do
      later = create(:availability_date_override, date: '2026-12-31')
      afternoon = create(:availability_date_override, date: '2026-12-24', start_time: '13:00', end_time: '14:00')
      morning = create(:availability_date_override, date: '2026-12-24', start_time: '08:00', end_time: '09:00')
      expect(described_class.listed).to(eq([morning, afternoon, later]))
    end
  end

  describe '#to_override' do
    it 'hands out the date, HH:MM wall-clock times and the kind' do
      override = create(:availability_date_override, kind: 'add', start_time: '18:00', end_time: '20:00')
      expect(override.to_override.to_h.values).to(eq([::Date.new(2026, 12, 24), '18:00', '20:00', :add]))
    end
  end
end
