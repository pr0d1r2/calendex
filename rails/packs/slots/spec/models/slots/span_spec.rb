# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

::RSpec.describe(::Slots::Span) do
  subject(:span) { described_class.new(from: 540, to: 600) }

  it 'reads "HH:MM" ranges as minutes of the day' do
    range = ::Availability::Weekly.new(weekday: 1, start_time: '09:05', end_time: '23:59')
    expect(described_class.of(range)).to(eq(described_class.new(from: 545, to: 1439)))
  end

  it 'reaches a span it overlaps or touches, not a later one' do
    reached = [580, 600, 601].map { |from| span.reaches?(described_class.new(from:, to: 700)) }
    expect(reached).to(eq([true, true, false]))
  end

  it 'joins to the further end' do
    expect([span.join(described_class.new(from: 560, to: 570)), span.join(described_class.new(from: 600, to: 660))])
      .to(eq([span, described_class.new(from: 540, to: 660)]))
  end

  it 'overlaps a range sharing a minute, not one touching its ends' do
    expect([span.overlaps?(599, 630), span.overlaps?(600, 630), span.overlaps?(500, 540)]).to(eq([true, false, false]))
  end

  it 'places each grid start so the slot ends by its end' do
    expect([span.grid(25), span.grid(60), span.grid(61)]).to(eq([[540, 565], [540], []]))
  end
end
