# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

# The owner's hours as wall-clock minutes (.:V3) and their DST mapping to
# UTC (.:V4).
::RSpec.describe(::Slots::Hours) do
  subject(:hours) { described_class.new(schedule) }

  let(:monday)   { ::Date.new(2026, 1, 5)                                                           }
  let(:weekly)   { [::Availability::Weekly.new(weekday: 1, start_time: '09:00', end_time: '12:00')] }
  let(:schedule) { ::Availability::Schedule.new(time_zone: 'Europe/Warsaw', weekly:, overrides:)    }
  let(:overrides) do
    [
      ::Availability::Override.new(date: monday, start_time: '11:00', end_time: '13:30', kind: :add),
      ::Availability::Override.new(date: monday, start_time: '15:00', end_time: '16:00', kind: :add),
      ::Availability::Override.new(date: monday, start_time: '10:00', end_time: '10:30', kind: :remove)
    ]
  end

  it 'takes today in the owner zone' do
    expect(hours.today(::Time.utc(2026, 1, 4, 23, 30))).to(eq(monday))
  end

  it 'merges overlapping open ranges and keeps apart ones' do
    expect(hours.spans(monday)).to(eq([::Slots::Span.new(from: 540, to: 810), ::Slots::Span.new(from: 900, to: 960)]))
  end

  it 'has no open ranges on a closed date' do
    expect(hours.spans(monday + 1)).to(eq([]))
  end

  it 'places candidates on each open range grid, minus removed ones' do
    expect(hours.candidates(monday, 60)).to(eq([540, 660, 720, 900]))
  end

  it 'maps a plain wall-clock minute to UTC' do
    expect(hours.instant(monday, 540)).to(eq(::Time.utc(2026, 1, 5, 8)))
  end

  it 'skips a nonexistent wall-clock minute' do
    expect(hours.instant(::Date.new(2026, 3, 29), 150)).to(be_nil)
  end

  it 'takes the first occurrence of a repeated wall-clock minute' do
    expect(hours.instant(::Date.new(2026, 10, 25), 150)).to(eq(::Time.utc(2026, 10, 25, 0, 30)))
  end
end
