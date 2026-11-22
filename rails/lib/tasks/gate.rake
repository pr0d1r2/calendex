# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# Gate rows in the root .pklith run these (rails C5); thresholds live here.
namespace :gate do
  desc 'flog: no method scores above 20'
  task flog: :environment do
    require_relative '../gate'
    require_relative '../gate/flog_threshold'
    files = ::Dir.glob(::Gate::SOURCES)
    abort unless ::Gate.clean?('flog', ::Gate::FlogThreshold.new(files, max: 20).offenders)
  end

  desc 'flay: no structural duplicate of mass 16 or more'
  task flay: :environment do
    require_relative '../gate'
    require_relative '../gate/flay_duplication'
    files = ::Dir.glob(::Gate::SOURCES)
    abort unless ::Gate.clean?('flay', ::Gate::FlayDuplication.new(files, mass: 16).offenders)
  end

  desc 'licenses: every bundled gem on the allow-list in config/licenses.yml'
  task licenses: :environment do
    require_relative '../gate'
    require_relative '../gate/license_allow_list'
    policy = ::YAML.load_file('config/licenses.yml')
    exceptions = policy['exceptions'].keys
    list = ::Gate::LicenseAllowList.new(::Bundler.load.specs, allowed: policy['allowed'], exceptions:)
    abort unless ::Gate.clean?('licenses', list.offenders)
  end
end
