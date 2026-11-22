# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

::RSpec.describe(::Availability::Offering) do
  let(:members) do
    %i[id slug name duration_min buffer_before_min buffer_after_min min_notice_min horizon_days questions]
  end

  it 'holds what slots computes with and booking shows' do
    expect(described_class.members).to(eq(members))
  end

  it 'is immutable' do
    expect(described_class.new(**members.index_with(0))).to(be_frozen)
  end
end
