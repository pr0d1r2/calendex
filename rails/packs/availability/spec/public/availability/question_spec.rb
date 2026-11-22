# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

::RSpec.describe(::Availability::Question) do
  it 'holds the answers[<key>] key, the label and whether it is required' do
    question = described_class.new(key: 'topic', label: 'Topic', required: true)
    expect(question.to_h).to(eq(key: 'topic', label: 'Topic', required: true))
  end
end
