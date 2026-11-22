# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'spec_helper'
::ENV['RAILS_ENV'] ||= 'test'
require_relative '../config/environment'
require 'capybara/rspec'
require 'rspec/rails'
require 'webmock/rspec'

::Rails.root.glob('spec/support/**/*.rb').each { |support| require support }

::ActiveRecord::Migration.maintain_test_schema!

::RSpec.configure do |config|
  config.use_transactional_fixtures = true
  config.infer_spec_type_from_file_location!
  config.filter_rails_from_backtrace!
  # Controller specs render the real templates: rspec-rails' stand-in
  # compiles an empty template under the real path, which resets that
  # template's view coverage (spec/support/template_compiles.rb).
  config.render_views
end
