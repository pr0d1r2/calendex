# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

# availability §I `availability_rules`.
::RSpec.describe(::Availability::AvailabilityRule) do
  subject(:rule) { build(:availability_rule) }

  it { is_expected.to(validate_presence_of(:weekday)) }
  it { is_expected.to(validate_numericality_of(:weekday).only_integer.is_in(0..6)) }

  it 'is refused by the database outside 0..6' do
    rule.weekday = 7
    expect { rule.save!(validate: false) }
      .to(raise_error(::ActiveRecord::StatementInvalid))
  end

  describe '.listed' do
    it 'orders by weekday, then start' do
      late = create(:availability_rule, weekday: 1, start_time: '13:00', end_time: '17:00')
      early = create(:availability_rule, weekday: 1, start_time: '09:00', end_time: '12:00')
      sunday = create(:availability_rule, weekday: 0)
      expect(described_class.listed).to(eq([sunday, early, late]))
    end
  end

  describe '#to_weekly' do
    it 'hands out the weekday and HH:MM wall-clock times' do
      expect(create(:availability_rule, weekday: 5, start_time: '08:30', end_time: '12:15').to_weekly)
        .to(eq(::Availability::Weekly.new(weekday: 5, start_time: '08:30', end_time: '12:15')))
    end
  end
end
