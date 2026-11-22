# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

::RSpec.describe(::ApplicationController) do
  it 'is an Action Controller' do
    expect(described_class.superclass).to(eq(::ActionController::Base))
  end
end
