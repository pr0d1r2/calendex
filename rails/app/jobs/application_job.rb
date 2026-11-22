# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# Base of every job; each job class names its own queue (rails C4).
class ApplicationJob < ::ActiveJob::Base
end
