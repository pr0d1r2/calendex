# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require_relative '../../../lib/gate/license_allow_list'

::RSpec.describe(::Gate::LicenseAllowList) do
  def spec(name, *licenses)
    ::Gem::Specification.new do |gem|
      gem.name = name
      gem.version = '1.0'
      gem.licenses = licenses
    end
  end

  def offenders(*specs)
    described_class.new(specs, allowed: %w[MIT], exceptions: %w[vetted]).offenders
  end

  it 'passes a gem under an allowed licence' do
    expect(offenders(spec('ok', 'MIT'))).to(be_empty)
  end

  it 'passes a dual-licensed gem when one licence is allowed' do
    expect(offenders(spec('dual', 'GPL-2.0', 'MIT'))).to(be_empty)
  end

  it 'passes a gem listed as an exception' do
    expect(offenders(spec('vetted'))).to(be_empty)
  end

  it 'names a gem outside the allow-list with its licences' do
    expect(offenders(spec('copyleft', 'GPL-3.0'))).to(eq(['copyleft 1.0 (GPL-3.0)']))
  end

  it 'names a gem that declares no licence' do
    expect(offenders(spec('silent'))).to(eq(['silent 1.0 (none)']))
  end
end
