# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require_relative 'boot'

# Rails itself first, then only the frameworks the spec uses.
require 'rails'

require 'action_controller/railtie'
require 'action_mailer/railtie'
require 'action_view/railtie'
require 'active_job/railtie'
require 'active_model/railtie'
require 'active_record/railtie'

::Bundler.require(*::Rails.groups)

module Calendex
  # The app shell (rails C2): names no pack; each pack wires itself in.
  class Application < ::Rails::Application
    config.load_defaults(8.1)
    config.autoload_lib(ignore: %w[assets calendex_filtered_path.rb gate gate.rb tasks])
    config.generators.system_tests = nil
    # Times stored in UTC (root V4).
    config.time_zone = 'UTC'
    # N+1 refused by default (rails C5).
    config.active_record.strict_loading_by_default = true
  end
end
