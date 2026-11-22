# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'stringio'
require_relative '../../lib/gate'

::RSpec.describe(::Gate) do
  let(:out) { ::StringIO.new }

  it 'is clean when nothing offends' do
    expect(described_class.clean?('flog', [], out:)).to(be(true))
  end

  it 'is not clean when something offends' do
    expect(described_class.clean?('flog', ['A#b 30.0'], out:)).to(be(false))
  end

  it 'prints each offender under its gate' do
    described_class.clean?('flog', ['A#b 30.0', 'C#d 25.0'], out:)

    expect(out.string).to(eq("flog: A#b 30.0\nflog: C#d 25.0\n"))
  end
end
