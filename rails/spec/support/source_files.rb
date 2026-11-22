# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'fileutils'
require 'tmpdir'

# A throwaway Ruby source for specs of the gate checks.
::RSpec.shared_context('with a source file') do
  let(:dir) { ::Dir.mktmpdir }

  after { ::FileUtils.remove_entry(dir) }

  def source(body)
    path = ::File.join(dir, 'sample.rb')
    ::File.write(path, body)
    [path]
  end
end
