# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../../support/google'

::RSpec.describe(::Calendar::Event) do
  describe '.from' do
    it 'reads the id and Meet link of the event fixture (.:V6)' do
      expect(described_class.from(::JSON.parse(::CalendarSpec.fixture('event')))).to(eq(::CalendarSpec.event))
    end

    it 'has no Meet link when Google made none' do
      expect(described_class.from(::JSON.parse('{"id":"e"}')).meet_url).to(be_nil)
    end
  end
end
