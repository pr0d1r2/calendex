# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

::RSpec.describe(::Mailing::ApplicationMailer) do
  it 'sends over SMTP to SMTP_URL, Mailpit by default (.:C7)' do
    expect(described_class.smtp_settings).to(include(address: 'localhost', port: 1025))
  end

  it 'sends from the owner' do
    expect(described_class.default[:from].call).to(eq('owner@example.com'))
  end
end
