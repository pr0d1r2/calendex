# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../support/cases'

# The slots pack's public API (slots §I fn) against the shared cases
# (slots V1, V3): fixtures/slots/basic.json for .:V3, dst.json for the
# Europe/Warsaw spring-forward and fall-back of .:V4 (slots V2).
::RSpec.describe(::Slots) do
  %w[basic dst].each do |file|
    context "with fixtures/slots/#{file}.json" do
      ::SlotsSpec.cases(file).each do |json|
        it json['name'] do
          expect(::SlotsSpec.iso(described_class.compute(::SlotsSpec.query(json)))).to(eq(json['expected']))
        end
      end
    end
  end

  it 'answers UTC Times' do
    starts = described_class.compute(::SlotsSpec.query(::SlotsSpec.cases('basic').first))
    expect(starts).to(all(be_utc))
  end
end
