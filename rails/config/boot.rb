# frozen_string_literal: true

# SPDX-License-Identifier: MIT
::ENV['BUNDLE_GEMFILE'] ||= ::File.expand_path('../Gemfile', __dir__)

# Bundler first: it puts the Gemfile's gems on the load path.
require 'bundler/setup'

# Then the boot cache, one of those gems.
require 'bootsnap/setup'
