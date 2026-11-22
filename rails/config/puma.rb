# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# Puma on 3101 (rails C7, root §I). Production: one worker per core and the
# Rails 8 default threads (root C8); elsewhere a single process.
require 'etc'

production = ::ENV.fetch('RAILS_ENV', 'development') == 'production'
threads_count = Integer(::ENV.fetch('RAILS_MAX_THREADS', '3'), 10)
threads threads_count, threads_count
port Integer(::ENV.fetch('PORT', '3101'), 10)
workers Integer(::ENV.fetch('WEB_CONCURRENCY', (production ? ::Etc.nprocessors : 0).to_s), 10)
preload_app!

plugin :tmp_restart
plugin :solid_queue if ::ENV['SOLID_QUEUE_IN_PUMA']
pidfile ::ENV['PIDFILE'] if ::ENV['PIDFILE']
