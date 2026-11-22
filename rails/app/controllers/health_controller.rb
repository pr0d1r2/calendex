# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# GET /up (root §I): 200 when the database answers, 503 when it does not.
class HealthController < ApplicationController
  # Pings the database; any Active Record error means it is unreachable.
  def show
    ::ApplicationRecord.with_connection { |connection| connection.select_value('SELECT 1') }
    head(:ok)
  rescue ::ActiveRecord::ActiveRecordError
    head(:service_unavailable)
  end
end
