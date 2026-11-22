# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

::RSpec.describe(::ApplicationJob) do
  it 'is an Active Job' do
    expect(described_class.superclass).to(eq(::ActiveJob::Base))
  end
end
