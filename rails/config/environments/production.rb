# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'active_support/core_ext/integer/time'

# Production as the benchmark runs it (root C8): local only, plain HTTP on
# localhost (root C3), no cache (root C4), jobs in the primary database
# (rails C4).
::Rails.application.configure do
  config.enable_reloading = false
  config.eager_load = true
  config.consider_all_requests_local = false
  config.secret_key_base = ::ENV.fetch('CALENDEX_SECRET_KEY')

  config.log_tags = [:request_id]
  config.logger = ::ActiveSupport::TaggedLogging.logger($stdout)
  config.log_level = ::ENV.fetch('RAILS_LOG_LEVEL', 'info')
  config.silence_healthcheck_path = '/up'
  config.active_support.report_deprecations = false

  config.cache_store = :null_store
  config.active_job.queue_adapter = :solid_queue

  config.i18n.fallbacks = true
  config.active_record.dump_schema_after_migration = false
  config.active_record.attributes_for_inspect = [:id]
end
