# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require_relative '../../../lib/gate/flay_duplication'
require_relative '../../support/source_files'

::RSpec.describe(::Gate::FlayDuplication) do
  include_context 'with a source file'

  let(:twin) do
    "  def %s(list)\n    " \
      "list.map { |item| item * 2 }.select(&:positive?).reject(&:zero?).sum + list.min.to_i - list.max.to_i\n  end\n"
  end

  it 'passes code without duplication' do
    files = source("class Lone\n#{format(twin, 'one')}end\n")

    expect(described_class.new(files, mass: 16).offenders).to(be_empty)
  end

  it 'names the locations of a structural duplicate' do
    files = source("class Twins\n#{format(twin, 'one')}#{format(twin, 'two')}end\n")

    expect(described_class.new(files, mass: 16).offenders).to(contain_exactly(a_string_including('sample.rb:2')))
  end
end
