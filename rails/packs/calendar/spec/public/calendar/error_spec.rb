# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

::RSpec.describe(::Calendar::Error) do
  it 'is a StandardError, so callers rescue it as one' do
    expect(described_class.new).to(be_a(::StandardError))
  end

  describe '.wrapping' do
    it 'answers the block' do
      expect(described_class.wrapping { 1 }).to(eq(1))
    end

    it 'turns a malformed reply into Calendar::Error, keeping the cause (.:V6)' do
      expect { described_class.wrapping { Integer(nil) } }
        .to(raise_error(an_instance_of(described_class).and(having_attributes(cause: be_a(::TypeError)))))
    end
  end
end
