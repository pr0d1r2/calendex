# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require_relative '../../../lib/gate/flog_threshold'
require_relative '../../support/source_files'

::RSpec.describe(::Gate::FlogThreshold) do
  include_context 'with a source file'

  it 'passes a simple method' do
    files = source("class Simple\n  def call = 1\nend\n")

    expect(described_class.new(files, max: 20).offenders).to(be_empty)
  end

  it 'names a method over the threshold with its score' do
    files = source("class Busy\n  def call(a)\n    a.b.c.d.e.f.g.h.i.j.k.l.m.n.o.p.q.r.s.t.u.v.w\n  end\nend\n")

    expect(described_class.new(files, max: 5).offenders).to(contain_exactly(a_string_starting_with('Busy#call ')))
  end
end
