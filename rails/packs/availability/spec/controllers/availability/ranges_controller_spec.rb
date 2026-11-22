# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

# The page shape /admin/availability and /admin/overrides share; their
# own specs drive it through their routes.
::RSpec.describe(::Availability::RangesController) do
  it 'is behind the owner session guard (.:V11)' do
    expect(described_class.superclass).to(eq(::Auth::AdminController))
  end

  it 'lists, adds and deletes, nothing else' do
    expect(described_class.action_methods).to(eq(::Set.new(%w[index create destroy])))
  end

  it 'is the base of both range pages' do
    pages = [::Availability::RulesController, ::Availability::OverridesController]
    expect(pages.map(&:superclass)).to(all(eq(described_class)))
  end
end
