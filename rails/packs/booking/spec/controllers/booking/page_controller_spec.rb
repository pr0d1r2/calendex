# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../../support/booking'

# Base of the booker pages; its helpers run in the pages' own specs.
::RSpec.describe(::Booking::PageController) do
  it 'is a public page, no owner guard (root §I)' do
    expect(described_class.superclass).to(eq(::ApplicationController))
  end
end
