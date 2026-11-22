# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

::RSpec.describe(::Mailing::Login) do
  it 'holds the recipient and the magic link' do
    login = described_class.new(email: 'owner@example.com', url: 'http://localhost:3101/login/t')
    expect(login.to_h).to(eq(email: 'owner@example.com', url: 'http://localhost:3101/login/t'))
  end
end
