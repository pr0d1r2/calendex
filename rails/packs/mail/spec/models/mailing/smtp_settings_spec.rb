# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

::RSpec.describe(::Mailing::SmtpSettings) do
  it 'reads host and port' do
    expect(described_class.parse('smtp://localhost:1025')).to(eq(address: 'localhost', port: 1025))
  end

  it 'reads decoded credentials when the URL names them' do
    expect(described_class.parse('smtp://me%40x:p%2Fw@mail.test:2525'))
      .to(eq(address: 'mail.test', port: 2525, user_name: 'me@x', password: 'p/w'))
  end
end
