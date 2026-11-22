# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# Coverage starts before any application code loads (rails V2): lines,
# branches and methods at 100%, ERB views included; the per-file floors in
# .simplecov_baseline.yml only ever tighten.
require 'simplecov'

::SimpleCov.start('rails') do
  enable_coverage :branch
  enable_coverage :method
  cover_views 'app/views/**/*.erb', 'packs/*/app/views/**/*.erb'
  cover '{app,lib,packs/*/app}/**/*.{rb,erb}'
  minimum_coverage line: 100, branch: 100, method: 100
  coverage(:line) { minimum 100, per: :file }
  coverage(:branch) { minimum 100, per: :file }
  coverage(:method) { minimum 100, per: :file }
end

::RSpec.configure do |config|
  config.expect_with(:rspec) do |expectations|
    expectations.include_chain_clauses_in_custom_matcher_descriptions = true
  end
  config.mock_with(:rspec) do |mocks|
    mocks.verify_partial_doubles = true
  end
  config.shared_context_metadata_behavior = :apply_to_host_groups
  config.filter_run_when_matching(:focus)
  config.example_status_persistence_file_path = '.rspec_status'
  config.disable_monkey_patching!
  config.order = :random
  ::Kernel.srand(config.seed)
end
